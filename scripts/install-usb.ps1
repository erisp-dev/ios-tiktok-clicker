<#
.SYNOPSIS
    Downloads TikTokClicker-unsigned.ipa from GitHub Actions and installs it onto a USB-connected iPhone.

.EXAMPLE
    .\scripts\install-usb.ps1
.EXAMPLE
    .\scripts\install-usb.ps1 -P12 .\cert.p12 -P12Pass "secret" -Provision .\embedded.mobileprovision
#>
[CmdletBinding()]
param(
    [string]$Repo = "erisp-dev/ios-tiktok-clicker",
    [string]$Ipa = "",
    [string]$P12 = "",
    [string]$P12Pass = "",
    [string]$Provision = "",
    [switch]$SkipWatch
)

$ErrorActionPreference = "Stop"

$ArtifactName = "TikTokClicker-unsigned-ipa"
$IpaFileName = "TikTokClicker-unsigned.ipa"
$SignedIpaName = "TikTokClicker-signed.ipa"
$WorkDir = Join-Path (Get-Location) ".ipa-deploy"

if (-not (Test-Path $WorkDir)) {
    New-Item -ItemType Directory -Path $WorkDir | Out-Null
}

Write-Host "==> [1/4] Fetching IPA from GitHub ($Repo)..." -ForegroundColor Cyan
if ($Ipa -ne "") {
    if (-not (Test-Path $Ipa)) {
        Write-Error "Local IPA not found at: $Ipa"
        exit 1
    }
    $TargetIpa = (Resolve-Path $Ipa).Path
    Write-Host "    Using local IPA: $TargetIpa"
} else {
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        Write-Error "GitHub CLI (gh) is required. Install via: winget install GitHub.cli"
        exit 1
    }

    if (-not $SkipWatch) {
        $activeRunId = gh run list --repo $Repo --limit 1 --json databaseId,status --jq '.[0] | select(.status != "completed") | .databaseId' 2>$null
        if ($activeRunId) {
            Write-Host "    Waiting for active GitHub Actions run #$activeRunId..."
            gh run watch $activeRunId --repo $Repo --exit-status
        }
    }

    $downloadedPath = Join-Path $WorkDir $IpaFileName
    if (Test-Path $downloadedPath) {
        Remove-Item $downloadedPath -Force
    }

    $latestRunId = gh run list --repo $Repo --status success --limit 1 --json databaseId --jq '.[0].databaseId' 2>$null
    if ($latestRunId) {
        Write-Host "    Downloading artifact from run #$latestRunId..."
        gh run download $latestRunId --repo $Repo --name $ArtifactName --dir $WorkDir
    } else {
        Write-Host "    No completed workflow artifact found; trying GitHub Release 'latest'..."
        gh release download latest --repo $Repo --pattern $IpaFileName --dir $WorkDir --clobber
    }

    if (-not (Test-Path $downloadedPath)) {
        Write-Error "Failed to download $IpaFileName."
        exit 1
    }
    $TargetIpa = (Resolve-Path $downloadedPath).Path
    $sizeMB = [Math]::Round((Get-Item $TargetIpa).Length / 1MB, 2)
    Write-Host "    Downloaded: $TargetIpa ($sizeMB MB)"
}

Write-Host ""
Write-Host "==> [2/4] Detecting USB-connected iPhone..." -ForegroundColor Cyan
$DeviceUdid = ""
if (Get-Command pymobiledevice3 -ErrorAction SilentlyContinue) {
    try {
        $usbJson = pymobiledevice3 usbmux list 2>$null | Out-String
        if ($usbJson -match '"UniqueDeviceID"\s*:\s*"([^"]+)"') {
            $DeviceUdid = $Matches[1]
        }
    } catch {}
}

if (-not $DeviceUdid -and (Get-Command idevice_id -ErrorAction SilentlyContinue)) {
    $DeviceUdid = (idevice_id -l 2>$null | Select-Object -First 1)
}

if (-not $DeviceUdid) {
    Write-Warning "No iPhone detected over USB."
    Write-Host "Troubleshooting checklist:"
    Write-Host "  1. Plug your iPhone into Windows via a USB data cable."
    Write-Host "  2. Install Apple Devices / iTunes (non-Microsoft Store or Apple Mobile Device Support)."
    Write-Host "  3. Unlock your iPhone and tap 'Trust This Computer'."
    Write-Host "  4. Install CLI tool: pip install pymobiledevice3"
    exit 1
}
Write-Host "    Detected iPhone UDID: $DeviceUdid"

Write-Host ""
Write-Host "==> [3/4] Checking code signature..." -ForegroundColor Cyan
$InstallIpa = $TargetIpa
if ($P12 -ne "" -and $Provision -ne "") {
    if (-not (Get-Command zsign -ErrorAction SilentlyContinue)) {
        Write-Error "zsign is required to sign with -P12 and -Provision. See https://github.com/zhlynn/zsign"
        exit 1
    }
    $SignedPath = Join-Path $WorkDir $SignedIpaName
    Write-Host "    Signing IPA with zsign..."
    $zsignArgs = @("-k", $P12, "-m", $Provision, "-o", $SignedPath, "-z", "9")
    if ($P12Pass -ne "") {
        $zsignArgs += @("-p", $P12Pass)
    }
    $zsignArgs += $TargetIpa
    & zsign @zsignArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Error "zsign failed with exit code $LASTEXITCODE"
        exit 1
    }
    $InstallIpa = $SignedPath
    Write-Host "    Signed IPA ready: $InstallIpa"
} else {
    Write-Host "    No -P12 / -Provision supplied; attempting direct install of $InstallIpa."
    Write-Host "    Note: Stock (non-jailbroken) iOS requires a signed IPA."
}

function Show-SigningHelp {
    Write-Host ""
    Write-Host "==================================================================" -ForegroundColor Yellow
    Write-Host " Direct USB install requires a signed IPA on stock iOS." -ForegroundColor Yellow
    Write-Host ""
    Write-Host " Ready-to-sideload IPA:"
    Write-Host "   $InstallIpa"
    Write-Host ""
    Write-Host " Option A — Sideloadly or AltServer (easiest, free Apple ID):"
    Write-Host "   1. Open Sideloadly (https://sideloadly.io) or AltServer."
    Write-Host "   2. Drag and drop the IPA above and sign with your Apple ID."
    Write-Host ""
    Write-Host " Option B — Pure CLI signing + USB install:"
    Write-Host "   .\scripts\install-usb.ps1 -Ipa `"$TargetIpa`" -P12 cert.p12 -P12Pass `"PASS`" -Provision embedded.mobileprovision"
    Write-Host "==================================================================" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "==> [4/4] Installing IPA onto iPhone over USB..." -ForegroundColor Cyan
if (Get-Command pymobiledevice3 -ErrorAction SilentlyContinue) {
    & pymobiledevice3 apps install --udid $DeviceUdid $InstallIpa
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Success! StreamTap installed on iPhone ($DeviceUdid)." -ForegroundColor Green
        exit 0
    }
    Show-SigningHelp
    exit 1
} elseif (Get-Command ideviceinstaller -ErrorAction SilentlyContinue) {
    & ideviceinstaller -u $DeviceUdid -i $InstallIpa
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Success! StreamTap installed on iPhone ($DeviceUdid)." -ForegroundColor Green
        exit 0
    }
    Show-SigningHelp
    exit 1
} elseif (Get-Command sideloadly -ErrorAction SilentlyContinue) {
    Write-Host "    Handing off to Sideloadly CLI..."
    & sideloadly --ipa $InstallIpa
} else {
    Write-Warning "Neither pymobiledevice3, ideviceinstaller, nor sideloadly was found in PATH."
    Show-SigningHelp
    exit 1
}
