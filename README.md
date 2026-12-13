# StreamTap (`ios-tiktok-clicker`)

A pure SwiftUI + `WKWebView` iOS auto-clicker and auto-scroller for TikTok targeting **iOS 16.0+**, built automatically into an unsigned `.ipa` on GitHub Actions (`macos-latest`) via XcodeGen — no local Mac or Xcode GUI required.

## Features

- **Full-Screen TikTok WebView:** Loads `https://www.tiktok.com` with a Mobile Safari User-Agent, persistent `WKWebsiteDataStore.default()` cookies/localStorage (login stays saved across restarts), and inline media playback enabled.
- **Draggable 48×48pt Target Reticle:** Translucent crosshair overlay you can drag anywhere on screen to aim taps/swipes, with a **Lock** toggle so accidental touches pass through to TikTok while running.
- **Ultra-Fast In-Page Tap Engine & ⚡ Turbo Mode:** Runs directly inside the WebView with zero per-tap Swift↔WebKit IPC overhead, DOM target caching, batched 10Hz stats reporting (live **CPS** readout), **1ms–2000ms** interval, **1x–10x multi-tap burst per tick**, optional **0–30ms** random jitter, and a one-tap **⚡ Turbo** preset (`1ms` × `10x` burst) with a 7ms/tick frame-budget guard so iOS stays responsive.
- **Auto-Scroll Mode:** Smoothly advances to the next TikTok video every `3s–60s` (+ configurable random jitter `0–5s`).
- **Collapsible Dark-Glass Floating HUD:** Draggable control pill with `Start/Stop`, `Tap / Scroll` mode switcher, speed & jitter sliders, action counter (tap to reset), reticle lock, keep-awake toggle, quick browser controls, and a minimize button.
- **Keep Screen Awake:** Automatically toggles `UIApplication.shared.isIdleTimerDisabled` while active so your iPhone doesn't auto-lock during AFK sessions.

---

## Automated `.ipa` Builds (GitHub Actions)

Every push to `main` (or manual **Actions → Build Unsigned iOS IPA → Run workflow**) generates `TikTokClicker.xcodeproj` with XcodeGen, archives the app with `CODE_SIGNING_ALLOWED=NO`, and publishes `TikTokClicker-unsigned.ipa` in two places:

1. **GitHub Actions Artifacts:** `Actions` → latest workflow run → `TikTokClicker-unsigned-ipa`
2. **GitHub Releases (`latest` tag):** `Releases` → `StreamTap (Latest Unsigned Build)` → `TikTokClicker-unsigned.ipa`

---

## Step-by-Step: USB Cable Setup & Sideloading onto iPhone

### 1. Prepare Your iPhone
1. Plug your iPhone into your PC/Mac using a **data-capable USB cable**.
2. Unlock your iPhone and tap **Trust** when the *"Trust This Computer?"* prompt appears (enter your passcode).
3. Enable **Developer Mode** on iOS 16+:
   - Open **Settings → Privacy & Security → Developer Mode**
   - Toggle **Developer Mode** ON and restart your iPhone when prompted.
   - *(If the Developer Mode toggle is not visible yet, it appears automatically right after your first sideloaded app is installed.)*

### 2. Option A — Install via USB Deployment Script (Linux / macOS / Windows)

Make sure [GitHub CLI (`gh`)](https://cli.github.com/) is installed and authenticated (`gh auth login`), and install `pymobiledevice3` (`pip install pymobiledevice3`) or `libimobiledevice` + `ideviceinstaller`.

**Linux / macOS:**
```bash
# Ensure usbmuxd is running on Linux:
# sudo systemctl start usbmuxd

./scripts/install-usb.sh
```

**Windows (PowerShell):**
```powershell
.\scripts\install-usb.ps1
```

**Signing with your own `.p12` + `embedded.mobileprovision` (CLI with `zsign`):**
```bash
./scripts/install-usb.sh \
  --p12 /path/to/cert.p12 \
  --p12-pass "YOUR_CERT_PASSWORD" \
  --provision /path/to/embedded.mobileprovision
```

### 3. Option B — Sideload with Sideloadly / AltStore / SideStore (Free Apple ID)

If you don't have a `.p12` signing certificate yet, these free tools sign `TikTokClicker-unsigned.ipa` with your normal Apple ID automatically:

- **Sideloadly (Windows / macOS over USB):**
  1. Download `TikTokClicker-unsigned.ipa` from [Releases (`latest`)](https://github.com/erisp-dev/ios-tiktok-clicker/releases/tag/latest) (or let `install-usb.sh` / `install-usb.ps1` download it to `.ipa-deploy/`).
  2. Open **Sideloadly**, select your USB-connected iPhone, drag `TikTokClicker-unsigned.ipa` into the window, enter your Apple ID, and click **Start**.
- **AltStore / SideStore:**
  1. Download `TikTokClicker-unsigned.ipa` directly on your iPhone (or transfer via AirDrop/USB).
  2. Open **AltStore** or **SideStore** → **My Apps** → `+` → select `TikTokClicker-unsigned.ipa`.
- **Trust the Developer Profile (first launch only):**
  - Go to **Settings → General → VPN & Device Management**, tap your Apple ID, and tap **Trust**.

---

## Project Structure

```text
ios-tiktok-clicker/
├── .github/workflows/build-ipa.yml   # macOS CI pipeline -> TikTokClicker-unsigned.ipa
├── project.yml                       # XcodeGen specification (iOS 16.0+)
├── scripts/
│   ├── install-usb.sh                # Linux/macOS download + USB deploy script
│   └── install-usb.ps1               # Windows PowerShell download + USB deploy script
└── TikTokClicker/
    ├── TikTokClickerApp.swift        # @main SwiftUI app entry point
    ├── Info.plist                    # App display name (StreamTap) & ATS web config
    ├── Assets.xcassets/              # AppIcon & AccentColor
    ├── Models/ClickerMode.swift      # Tap/Scroll modes & default bounds
    ├── Engine/ClickerEngine.swift    # Scheduling, jitter, JS touch/scroll dispatch, idle timer
    └── Views/
        ├── ContentView.swift         # Root full-screen layout
        ├── WebViewContainer.swift    # Persistent WKWebView wrapper
        ├── TargetReticleView.swift   # 48x48pt draggable/lockable target overlay
        └── FloatingHUDView.swift     # Collapsible dark-glass control pill
```
