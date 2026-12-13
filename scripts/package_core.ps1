# Packs a herdr-core (hc) build like upstream's x64 zip, with an ARM64 ConPTY.
#
#   package_core.ps1 -Src <herdr-core checkout> -Version 0.1.23 -Out <dir>
#
# hc loads conpty\conpty.dll from beside itself, so it must match hc's
# architecture: an x64 DLL would fail every terminal start. conpty.dll starts
# OpenConsole.exe from the subfolder named after the machine (conpty\arm64).
# The ConPTY package is the one upstream pins in scripts\fetch-conpty.ps1.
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

$exe = Join-Path $Src "target\aarch64-pc-windows-msvc\release\herdr-core.exe"
Assert-Arm64 $exe
Assert-StaticCrt $exe
Assert-Version $exe $Version

$fetch = Get-Content -Raw (Join-Path $Src "scripts\fetch-conpty.ps1")
$url = [regex]::Match($fetch, '(?m)^\$url\s*=\s*"([^"]+)"').Groups[1].Value
$conptyVersion = [regex]::Match($fetch, '(?m)^\$version\s*=\s*"([^"]+)"').Groups[1].Value
$nupkgSha = [regex]::Match($fetch, '(?m)^\s*nupkg\s*=\s*"([0-9a-f]{64})"').Groups[1].Value
if (-not $url -or -not $conptyVersion -or -not $nupkgSha) { throw "cannot read the pinned ConPTY from scripts\fetch-conpty.ps1" }
$url = $url.Replace('$version', $conptyVersion)

$work = Join-Path $env:RUNNER_TEMP "conpty-$conptyVersion"
$nupkg = "$work.zip"
Invoke-WebRequest -UseBasicParsing $url -OutFile $nupkg
$got = Get-Sha256 $nupkg
if ($got -ne $nupkgSha) { throw "ConPTY package sha256 $got, expected $nupkgSha" }
Expand-Archive -Force $nupkg $work

$stage = Join-Path $env:RUNNER_TEMP "herdr-core-stage"
New-Item -ItemType Directory -Force "$stage\conpty\arm64", "$stage\THIRD-PARTY-NOTICES" | Out-Null
Copy-Item $exe $stage
Copy-Item (Join-Path $work "runtimes\win-arm64\native\conpty.dll") "$stage\conpty\conpty.dll"
Copy-Item (Join-Path $work "build\native\runtimes\arm64\OpenConsole.exe") "$stage\conpty\arm64\OpenConsole.exe"
foreach ($file in "$stage\conpty\conpty.dll", "$stage\conpty\arm64\OpenConsole.exe") {
    Assert-Arm64 $file
    Assert-MicrosoftSigned $file
}
Copy-Item (Join-Path $Src "LICENSE") $stage
Copy-Item (Join-Path $Src "crates\herdr-core\THIRD-PARTY-NOTICES") "$stage\THIRD-PARTY-NOTICES\herdr-core.txt"
Copy-Item (Join-Path $Src "distribution\windows\*") "$stage\THIRD-PARTY-NOTICES\"

$zip = Join-Path $Out "herdr-core-windows-aarch64.zip"
# Windows' own tar, which is also what hc's installer unpacks with.
& (Join-Path $env:SystemRoot "System32\tar.exe") -a -cf $zip -C $stage herdr-core.exe conpty LICENSE THIRD-PARTY-NOTICES
if ($LASTEXITCODE) { throw "zip failed" }

Copy-Item (Join-Path $Src "distribution\install.ps1") (Join-Path $Out "install.ps1")
Write-Host "packed $zip ($(Get-Sha256 $zip))"
