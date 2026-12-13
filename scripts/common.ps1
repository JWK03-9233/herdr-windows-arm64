# Shared checks for the packaging scripts. Dot-source it: . "$PSScriptRoot\common.ps1"

$ErrorActionPreference = "Stop"

function Get-Sha256([string]$Path) {
    # .NET, not Get-FileHash: that cmdlet fails when PowerShell 7 starts 5.1.
    $stream = [IO.File]::OpenRead($Path)
    try {
        return -join ([Security.Cryptography.SHA256]::Create().ComputeHash($stream) | ForEach-Object { $_.ToString("x2") })
    } finally {
        $stream.Close()
    }
}

# The COFF machine field: 0xAA64 is ARM64, 0x8664 is x64.
function Get-PeMachine([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $peOffset = [BitConverter]::ToInt32($bytes, 0x3C)
    if ([Text.Encoding]::ASCII.GetString($bytes, $peOffset, 4) -ne "PE`0`0") { throw "$Path is not a PE image" }
    return [BitConverter]::ToUInt16($bytes, $peOffset + 4)
}

function Assert-Arm64([string]$Path) {
    $machine = Get-PeMachine $Path
    if ($machine -ne 0xAA64) { throw ("{0} is built for machine 0x{1:x4}, not ARM64" -f $Path, $machine) }
    Write-Host "ok: $Path is ARM64"
}

# Nothing that links the Visual C++ runtime DLLs, which a clean ARM64 Windows lacks.
function Assert-StaticCrt([string]$Path) {
    $text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($Path)).ToLower()
    foreach ($dll in "vcruntime140", "msvcp140", "api-ms-win-crt-") {
        if ($text.Contains($dll)) { throw "$Path imports $dll" }
    }
    Write-Host "ok: $Path has a static C runtime"
}

function Assert-MicrosoftSigned([string]$Path) {
    $signature = Get-AuthenticodeSignature $Path
    $subject = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { "" }
    if ($signature.Status -ne "Valid" -or $subject -notlike "*Microsoft Corporation*") {
        throw "$Path is not validly signed by Microsoft: $($signature.Status) $subject"
    }
    Write-Host "ok: $Path is signed by Microsoft"
}

# Runs a program with captured output and a time limit. PowerShell's `&`
# never waits for a GUI-subsystem program (herdr-app), and a hang should fail
# the check, not use up the job's time. Output goes to files, not pipes: hc
# starts a background core that inherits the handles, and a pipe it holds
# open would never reach end of file.
function Invoke-Captured([string]$Exe, [string]$Arguments, [int]$TimeoutSeconds = 60) {
    $stdout = [IO.Path]::GetTempFileName()
    $stderr = [IO.Path]::GetTempFileName()
    try {
        $process = Start-Process -FilePath $Exe -ArgumentList $Arguments -NoNewWindow -PassThru `
            -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        # Without an early handle, Start-Process can lose the exit code.
        $null = $process.Handle
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            $process.Kill($true)
            throw "$Exe $Arguments did not finish within $TimeoutSeconds s"
        }
        $process.WaitForExit()
        $output = "$(Get-Content -Raw $stdout)$(Get-Content -Raw $stderr)".Trim()
        return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $output }
    } finally {
        # A background process may still hold them open.
        Remove-Item $stdout, $stderr -ErrorAction SilentlyContinue
    }
}

function Assert-Version([string]$Exe, [string]$Version) {
    $result = Invoke-Captured $Exe "--version"
    if ($result.ExitCode -ne 0) { throw "$Exe --version failed with exit code $($result.ExitCode): $($result.Output)" }
    if ($result.Output -notmatch "(^|[^0-9.])$([regex]::Escape($Version))([^0-9.]|$)" -or $result.Output -match "preview") {
        throw "$Exe reports '$($result.Output)', expected $Version"
    }
    Write-Host "ok: $Exe reports $($result.Output)"
}
