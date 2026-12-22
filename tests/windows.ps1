$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot\.."
function Run-Checked([string]$program,[string]$argument) {
    $proc = Start-Process $program -ArgumentList $argument -Wait -PassThru
    if ($proc.ExitCode -ne 0) {
        $log = Join-Path (Split-Path $program) 'test-error.txt'
        if (Test-Path $log) { Get-Content $log }
        throw "$program failed with code $($proc.ExitCode)"
    }
}

# A hidden WARP render checks all four D3D shader entry points without touching the desktop.
Run-Checked '.\build\AmberEye.exe' '--self-test'
if ($env:GITHUB_ACTIONS -ne 'true') { return }
$dest = Join-Path $env:LOCALAPPDATA 'Programs\AmberEye'
if (Test-Path $dest) { throw 'Installation test requires a clean runner' }
Run-Checked '.\dist\AmberEye-Windows-x64-Setup.exe' '/S'
try {
    Run-Checked "$dest\AmberEye.exe" '--self-test'
} finally {
    Run-Checked "$dest\Uninstall.exe" '/S'
}
if (Test-Path "$dest\AmberEye.exe") { throw 'Uninstall failed' }
