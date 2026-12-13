# Installs the x86_64 build of Zig and points ZIG and PATH at it.
#
#   setup_zig.ps1 -Version 0.16.0
#
# Zig's own aarch64-windows build crashes (0xc0000005) in the `zig build` of
# ghostty, although `zig version` works. The x86_64 build runs under Windows'
# x64 emulation and cross-compiles the same ARM64 code: only the build tool
# is emulated, never what it produces. The archive is checked against the
# SHA-256 that ziglang.org lists for it.
param([Parameter(Mandatory)][string]$Version)
. "$PSScriptRoot\common.ps1"

$index = Invoke-RestMethod -UseBasicParsing "https://ziglang.org/download/index.json"
$entry = $index.$Version.'x86_64-windows'
if (-not $entry) { throw "ziglang.org lists no x86_64-windows build of Zig $Version" }

$zip = Join-Path $env:RUNNER_TEMP "zig-$Version.zip"
Invoke-WebRequest -UseBasicParsing $entry.tarball -OutFile $zip
$got = Get-Sha256 $zip
if ($got -ne $entry.shasum) { throw "Zig archive sha256 $got, expected $($entry.shasum)" }
Expand-Archive -Force $zip $env:RUNNER_TEMP

$dir = Join-Path $env:RUNNER_TEMP ([IO.Path]::GetFileNameWithoutExtension(([Uri]$entry.tarball).AbsolutePath))
$zig = Join-Path $dir "zig.exe"
if ((Get-PeMachine $zig) -ne 0x8664) { throw "$zig is not the x86_64 build" }
& $zig version
if ($LASTEXITCODE) { throw "$zig does not run" }
"ZIG=$zig" >> $env:GITHUB_ENV
$dir >> $env:GITHUB_PATH
