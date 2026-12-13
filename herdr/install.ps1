# Installs or updates the unofficial native Windows ARM64 build of herdr:
#
#   irm https://johnnyjack123.github.io/herdr-windows-arm64/herdr/install.ps1 | iex
#
# Downloads the build named in https://johnnyjack123.github.io/herdr-windows-arm64/herdr/latest.json, checks its
# SHA-256, and hands it to herdr's own installer (patched for ARM64) as a
# local package. The result has the same layout as an official install
# under %USERPROFILE%\.herdr, and `herdr update` keeps using this mirror.

# Its own scope: under `irm | iex` it would otherwise set the caller's variables.
& {
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

# throw, not exit: under `irm | iex`, exit would close the person's window.
function Fail($why) { throw "herdr (ARM64): $why" }

$mirror = "https://johnnyjack123.github.io/herdr-windows-arm64"
$arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
if ($arch -ne "ARM64") { Fail "this is a Windows ARM64 build; on $arch use the official installer from https://herdr.dev" }
if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) { Fail "needs curl.exe (Windows 10 1803 or newer)" }

$tmp = Join-Path ([IO.Path]::GetTempPath()) "herdr-arm64-$PID"
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
    curl.exe -fsSL "$mirror/herdr/latest.json" -o "$tmp\latest.json"
    if ($LASTEXITCODE) { Fail "cannot reach $mirror" }
    $m = Get-Content -Raw "$tmp\latest.json" | ConvertFrom-Json
    $asset = $m.assets.'windows-aarch64'
    $url = if ($asset -is [string]) { $asset } else { $asset.url }
    $sha = $m.sha256.'windows-aarch64'
    if (-not $url -or -not $sha) { Fail "no windows-aarch64 build in $mirror/herdr/latest.json" }

    Write-Host "Downloading herdr $($m.version) for Windows ARM64..."
    curl.exe -fsSL $url -o "$tmp\herdr.zip"
    if ($LASTEXITCODE) { Fail "download failed: $url" }
    # .NET, not Get-FileHash: that one fails when PowerShell 7 starts 5.1.
    $stream = [IO.File]::OpenRead("$tmp\herdr.zip")
    try { $got = -join ([Security.Cryptography.SHA256]::Create().ComputeHash($stream) | ForEach-Object { $_.ToString("x2") }) } finally { $stream.Close() }
    if ($got -ne $sha) { Fail "the download is damaged (checksum mismatch); try again" }

    curl.exe -fsSL "$mirror/herdr/upstream-install.ps1" -o "$tmp\install.ps1"
    if ($LASTEXITCODE) { Fail "cannot download herdr's installer" }

    # Windows PowerShell 5.1 runs the installer, as `herdr update` does. An
    # inherited PowerShell 7 module path breaks its cmdlet autoloading.
    $powershell = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    $modulePath = $env:PSModulePath
    $env:PSModulePath = $null
    try {
        & $powershell -NoProfile -ExecutionPolicy Bypass -File "$tmp\install.ps1" -Channel stable `
            -LocalPackagePath "$tmp\herdr.zip" -LocalPackageFormat zip `
            -LocalPackageIdentity $m.version -LocalPackageSha256 $sha
    } finally {
        $env:PSModulePath = $modulePath
    }
    if ($LASTEXITCODE) { Fail "herdr's installer failed (exit $LASTEXITCODE)" }
    Write-Host "Restart running herdr sessions (detach, then herdr server stop) to switch them to the ARM64 build."
} finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
}
