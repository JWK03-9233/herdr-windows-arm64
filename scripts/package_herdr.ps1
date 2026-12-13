# Packs a herdr (TUI) build the way upstream packs its x64 build.
#
#   package_herdr.ps1 -Src <herdr checkout> -Version 0.9.5 -Out <dir>
#
# Uses upstream's own ConPTY packager, so the zip has the layout herdr's
# installer expects. On ARM64, herdr itself uses the ConPTY that ships with
# Windows (its bundled one is x64-only by design); the bundle stays because
# toast notifications start conpty\x64\OpenConsole.exe.
param(
    [Parameter(Mandatory)][string]$Src,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$Out
)
. "$PSScriptRoot\common.ps1"

# Absolute paths: .NET calls resolve relative ones against the process
# directory, which need not be PowerShell's current location.
$Src = (Resolve-Path $Src).Path
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path

$exe = Join-Path $Src "target\aarch64-pc-windows-msvc\release\herdr.exe"
Assert-Arm64 $exe
Assert-StaticCrt $exe
Assert-Version $exe $Version

$packager = Join-Path $Src "scripts\package_windows_conpty.py"
$nupkg = Join-Path $env:RUNNER_TEMP "Microsoft.Windows.Console.ConPTY.nupkg"
$stage = Join-Path $env:RUNNER_TEMP "herdr-windows-aarch64"
$zip = Join-Path $Out "herdr-windows-aarch64.zip"

python $packager stage --package $nupkg --herdr-exe $exe --output-dir $stage
if ($LASTEXITCODE) { throw "staging failed" }
foreach ($relative in "conpty\conpty.dll", "conpty\x64\OpenConsole.exe", "conpty\arm64\OpenConsole.exe") {
    Assert-MicrosoftSigned (Join-Path $stage $relative)
}
python $packager archive --stage-dir $stage --output $zip
if ($LASTEXITCODE) { throw "archiving failed" }

# The patched installer: the mirror serves it next to the zip.
Copy-Item (Join-Path $Src "distribution\install.ps1") (Join-Path $Out "install.ps1")
Write-Host "packed $zip ($(Get-Sha256 $zip))"
