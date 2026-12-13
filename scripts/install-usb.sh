#!/usr/bin/env bash
set -euo pipefail

REPO="${REPO:-erisp-dev/ios-tiktok-clicker}"
ARTIFACT_NAME="TikTokClicker-unsigned-ipa"
IPA_FILE="TikTokClicker-unsigned.ipa"
SIGNED_IPA="TikTokClicker-signed.ipa"
WORK_DIR="${WORK_DIR:-$(pwd)/.ipa-deploy}"
LOCAL_IPA=""
P12_FILE=""
P12_PASS=""
PROVISION_FILE=""
SKIP_WATCH=0

usage() {
  cat <<'EOF'
Usage: ./scripts/install-usb.sh [options]

Downloads the latest built TikTokClicker-unsigned.ipa from GitHub Actions,
detects your USB-connected iPhone, optionally signs it with zsign, and installs it.

Options:
  --repo <owner/repo>        GitHub repository (default: erisp-dev/ios-tiktok-clicker)
  --ipa <path>               Use an existing local .ipa file instead of downloading
  --p12 <path>               Path to Apple signing certificate (.p12) for zsign
  --p12-pass <password>      Password for the .p12 certificate
  --provision <path>         Path to embedded.mobileprovision profile for zsign
  --skip-watch               Do not wait for an in-progress workflow run
  -h, --help                 Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) REPO="$2"; shift 2 ;;
    --ipa) LOCAL_IPA="$2"; shift 2 ;;
    --p12) P12_FILE="$2"; shift 2 ;;
    --p12-pass) P12_PASS="$2"; shift 2 ;;
    --provision) PROVISION_FILE="$2"; shift 2 ;;
    --skip-watch) SKIP_WATCH=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

mkdir -p "$WORK_DIR"

echo "==> [1/4] Fetching IPA from GitHub ($REPO)..."
if [[ -n "$LOCAL_IPA" ]]; then
  if [[ ! -f "$LOCAL_IPA" ]]; then
    echo "Error: Local IPA not found at $LOCAL_IPA" >&2
    exit 1
  fi
  TARGET_IPA="$LOCAL_IPA"
  echo "    Using local IPA: $TARGET_IPA"
else
  if ! command -v gh >/dev/null 2>&1; then
    echo "Error: GitHub CLI (gh) is required. Install from https://cli.github.com/" >&2
    exit 1
  fi

  if [[ "$SKIP_WATCH" -eq 0 ]]; then
    ACTIVE_RUN_ID="$(gh run list --repo "$REPO" --limit 1 --json databaseId,status --jq '.[0] | select(.status != "completed") | .databaseId' || true)"
    if [[ -n "$ACTIVE_RUN_ID" ]]; then
      echo "    Waiting for active GitHub Actions run #$ACTIVE_RUN_ID..."
      gh run watch "$ACTIVE_RUN_ID" --repo "$REPO" --exit-status
    fi
  fi

  LATEST_RUN_ID="$(gh run list --repo "$REPO" --status success --limit 1 --json databaseId --jq '.[0].databaseId' || true)"
  rm -rf "$WORK_DIR/$ARTIFACT_NAME" "$WORK_DIR/$IPA_FILE"

  if [[ -n "$LATEST_RUN_ID" ]]; then
    echo "    Downloading artifact from run #$LATEST_RUN_ID..."
    gh run download "$LATEST_RUN_ID" --repo "$REPO" --name "$ARTIFACT_NAME" --dir "$WORK_DIR"
    TARGET_IPA="$WORK_DIR/$IPA_FILE"
  else
    echo "    No completed workflow artifact found; trying GitHub Release 'latest'..."
    gh release download latest --repo "$REPO" --pattern "$IPA_FILE" --dir "$WORK_DIR" --clobber
    TARGET_IPA="$WORK_DIR/$IPA_FILE"
  fi

  if [[ ! -f "$TARGET_IPA" ]]; then
    echo "Error: Failed to download $IPA_FILE." >&2
    exit 1
  fi
  echo "    Downloaded: $TARGET_IPA ($(du -h "$TARGET_IPA" | awk '{print $1}'))"
fi

echo ""
echo "==> [2/4] Detecting USB-connected iPhone..."
DEVICE_UDID=""
if command -v pymobiledevice3 >/dev/null 2>&1; then
  USB_OUTPUT="$(pymobiledevice3 usbmux list 2>/dev/null || true)"
  if echo "$USB_OUTPUT" | grep -q "UniqueDeviceID"; then
    DEVICE_UDID="$(echo "$USB_OUTPUT" | grep -oE '"UniqueDeviceID"\s*:\s*"[^"]+"' | head -n1 | cut -d'"' -f4 || true)"
  fi
fi

if [[ -z "$DEVICE_UDID" ]] && command -v idevice_id >/dev/null 2>&1; then
  DEVICE_UDID="$(idevice_id -l 2>/dev/null | head -n1 || true)"
fi

if [[ -z "$DEVICE_UDID" ]]; then
  echo "Error: No iPhone detected over USB." >&2
  echo "Troubleshooting checklist:" >&2
  echo "  1. Plug your iPhone directly into your computer with a data-capable USB cable." >&2
  echo "  2. Unlock your iPhone and tap 'Trust This Computer' when prompted." >&2
  echo "  3. On Linux, ensure 'usbmuxd' is installed and running: sudo systemctl start usbmuxd" >&2
  echo "  4. Install USB tools: pip install pymobiledevice3   (or: sudo apt install libimobiledevice-utils ideviceinstaller)" >&2
  exit 1
fi
echo "    Detected iPhone UDID: $DEVICE_UDID"

echo ""
echo "==> [3/4] Checking code signature..."
INSTALL_IPA="$TARGET_IPA"
if [[ -n "$P12_FILE" && -n "$PROVISION_FILE" ]]; then
  if ! command -v zsign >/dev/null 2>&1; then
    echo "Error: zsign is not installed. Build/install zsign from https://github.com/zhlynn/zsign" >&2
    exit 1
  fi
  SIGNED_PATH="$WORK_DIR/$SIGNED_IPA"
  echo "    Signing IPA with zsign..."
  ZSIGN_ARGS=(-k "$P12_FILE" -m "$PROVISION_FILE" -o "$SIGNED_PATH" -z 9)
  if [[ -n "$P12_PASS" ]]; then
    ZSIGN_ARGS+=(-p "$P12_PASS")
  fi
  zsign "${ZSIGN_ARGS[@]}" "$TARGET_IPA"
  INSTALL_IPA="$SIGNED_PATH"
  echo "    Signed IPA ready: $INSTALL_IPA"
else
  echo "    No --p12 / --provision supplied; attempting direct install of $INSTALL_IPA."
  echo "    Note: Stock (non-jailbroken) iOS requires a signed IPA."
fi

echo ""
echo "==> [4/4] Installing IPA onto iPhone over USB..."
install_failed() {
  echo ""
  echo "=================================================================="
  echo " Direct USB install could not complete (unsigned IPA or missing"
  echo " Apple provisioning profile)."
  echo ""
  echo " Ready-to-sideload IPA location:"
  echo "   $INSTALL_IPA"
  echo ""
  echo " Next steps (choose one):"
  echo "   Option A — Sideloadly / AltServer / SideStore (easiest, free Apple ID):"
  echo "     Open Sideloadly or AltStore, connect iPhone via USB, and select:"
  echo "     $INSTALL_IPA"
  echo ""
  echo "   Option B — Pure CLI signing + USB install:"
  echo "     Export your Apple .p12 certificate and embedded.mobileprovision,"
  echo "     install zsign + pymobiledevice3, then re-run:"
  echo "       ./scripts/install-usb.sh \\"
  echo "         --ipa \"$TARGET_IPA\" \\"
  echo "         --p12 /path/to/cert.p12 \\"
  echo "         --p12-pass 'YOUR_PASS' \\"
  echo "         --provision /path/to/embedded.mobileprovision"
  echo "=================================================================="
}

if command -v pymobiledevice3 >/dev/null 2>&1; then
  if pymobiledevice3 apps install --udid "$DEVICE_UDID" "$INSTALL_IPA"; then
    echo "Success! StreamTap installed on iPhone ($DEVICE_UDID)."
    exit 0
  else
    install_failed
    exit 1
  fi
elif command -v ideviceinstaller >/dev/null 2>&1; then
  if ideviceinstaller -u "$DEVICE_UDID" -i "$INSTALL_IPA" 2>/dev/null || ideviceinstaller -u "$DEVICE_UDID" install "$INSTALL_IPA"; then
    echo "Success! StreamTap installed on iPhone ($DEVICE_UDID)."
    exit 0
  else
    install_failed
    exit 1
  fi
elif command -v sideloadly >/dev/null 2>&1; then
  echo "    Handing off to Sideloadly CLI..."
  sideloadly --ipa "$INSTALL_IPA"
else
  echo "Error: Neither 'pymobiledevice3', 'ideviceinstaller', nor 'sideloadly' was found in PATH." >&2
  install_failed
  exit 1
fi
