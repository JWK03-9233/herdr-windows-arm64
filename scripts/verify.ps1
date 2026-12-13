# Runs each fresh build on an ARM64 machine before anything is published.
#
#   verify.ps1 -Artifacts <dir>     versions in $env:HERDR, $env:CORE, $env:APP
#
# The builds are cross-compiled on x64, so this is the first time they run.
# A product passes when its executable is ARM64 and reports its version, and:
#   herdr       its patched installer installs it from the local package
#   herdr-core  its patched installer installs it, and `hc run` runs a
#               command in a terminal, which exercises the ARM64 ConPTY
#   herdr-app   (the version check only: its installer needs a live mirror)
# Writes `herdr=`, `core=`, `app=` (the version when it passed, else empty)
# and `failed=true|false` to $GITHUB_OUTPUT. It never stops at the first
# failure, so one broken product does not hold back the others.
param([Parameter(Mandatory)][string]$Artifacts)
. "$PSScriptRoot\common.ps1"

$Artifacts = (Resolve-Path $Artifacts).Path
$powershell = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"

# The installers run in Windows PowerShell 5.1, like herdr's updater runs
# them; an inherited PowerShell 7 module path breaks its cmdlet autoloading.
function Invoke-Installer([string[]]$Arguments) {
    $modulePath = $env:PSModulePath
    $env:PSModulePath = $null
    try {
        & $powershell -NoProfile -ExecutionPolicy Bypass -File @Arguments
    } finally {
        $env:PSModulePath = $modulePath
    }
    if ($LASTEXITCODE) { throw "installer failed with exit code $LASTEXITCODE" }
}

function Test-Herdr([string]$Version) {
    $dir = Join-Path $Artifacts "herdr"
    $zip = Join-Path $dir "herdr-windows-aarch64.zip"
    Invoke-Installer @((Join-Path $dir "install.ps1"), "-Channel", "stable",
        "-LocalPackagePath", $zip, "-LocalPackageFormat", "zip",
        "-LocalPackageIdentity", $Version, "-LocalPackageSha256", (Get-Sha256 $zip))
    $exe = Join-Path $env:USERPROFILE ".herdr\packages\standalone\releases\$Version-aarch64-pc-windows-msvc\herdr.exe"
    if (-not (Test-Path $exe)) { throw "the installer did not create $exe" }
    Assert-Arm64 $exe
    Assert-Version $exe $Version
}

function Test-Core([string]$Version) {
    $dir = Join-Path $Artifacts "herdr-core"
    # A local install deletes its zip and the installer afterwards.
    $work = Join-Path $env:RUNNER_TEMP "core-install"
    New-Item -ItemType Directory -Force $work | Out-Null
    Copy-Item (Join-Path $dir "herdr-core-windows-aarch64.zip"), (Join-Path $dir "install.ps1") $work
    Invoke-Installer @((Join-Path $work "install.ps1"), (Join-Path $work "herdr-core-windows-aarch64.zip"))

    $installed = Join-Path $env:LOCALAPPDATA "Programs\herdr-core"
    foreach ($file in "herdr-core.exe", "conpty\conpty.dll", "conpty\arm64\OpenConsole.exe") {
        Assert-Arm64 (Join-Path $installed $file)
    }
    $hc = Join-Path $installed "herdr-core.exe"
    Assert-Version $hc $Version

    $marker = "herdr-arm64-terminal-ok"
    $run = Invoke-Captured $hc "run cmd /c echo $marker" 180
    if ($run.ExitCode -ne 0 -or $run.Output -notmatch $marker) {
        throw "hc run did not show the command's output (exit $($run.ExitCode)): $($run.Output)"
    }
    Write-Host "ok: hc ran a command in an ARM64 ConPTY terminal"
}

function Test-App([string]$Version) {
    $unpacked = Join-Path $env:RUNNER_TEMP "app-unpacked"
    New-Item -ItemType Directory -Force $unpacked | Out-Null
    & (Join-Path $env:SystemRoot "System32\tar.exe") -xzf (Join-Path $Artifacts "herdr-app\herdr-app-windows-aarch64.tar.gz") -C $unpacked
    if ($LASTEXITCODE) { throw "cannot unpack the app" }
    $exe = Join-Path $unpacked "herdr-app\herdr-app.exe"
    Assert-Arm64 $exe
    Assert-Version $exe $Version
}

$failed = $false
foreach ($product in @(
        @{ Key = "herdr"; Version = $env:HERDR; Test = ${function:Test-Herdr} },
        @{ Key = "core"; Version = $env:CORE; Test = ${function:Test-Core} },
        @{ Key = "app"; Version = $env:APP; Test = ${function:Test-App} })) {
    $passed = ""
    if ($product.Version) {
        Write-Host "::group::$($product.Key) $($product.Version)"
        try {
            & $product.Test $product.Version
            $passed = $product.Version
        } catch {
            Write-Host "::error::$($product.Key) $($product.Version) failed on ARM64: $_"
            $failed = $true
        }
        Write-Host "::endgroup::"
    }
    "$($product.Key)=$passed" >> $env:GITHUB_OUTPUT
}
"failed=$($failed.ToString().ToLower())" >> $env:GITHUB_OUTPUT
