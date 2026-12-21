# Run in a disposable Windows account with no existing PinMark installation.
$ErrorActionPreference = 'Stop'
$package = Join-Path $PSScriptRoot 'artifacts\PinMark-0.6.2-Windows-x64-Setup.exe'
$base = Join-Path $env:LOCALAPPDATA 'Programs\PinMark'
$exe = Join-Path $base 'PinMark.exe'
$log = Join-Path $env:TEMP ('PinMark-Test-' + [guid]::NewGuid() + '.txt')
if (Test-Path $base) { throw 'Use a clean account. This test never replaces an installation.' }
function Run-Checked([string]$path, [string[]]$arguments) {
    $task = Start-Process -FilePath $path -ArgumentList $arguments -PassThru
    if (!$task.WaitForExit(60000)) { $task.Kill(); throw "Timed out running $path" }
    if ($task.ExitCode -ne 0) { throw "Exit code $($task.ExitCode) from $path" }
}
try {
    Run-Checked $package @('/S')
    if (!(Test-Path $exe)) { throw 'Application missing' }
    if (!(Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\PinMark.lnk")) { throw 'Start menu shortcut missing' }
    Run-Checked $exe @('--self-test', ('"' + $log + '"'))
    if ((Get-Content $log -Tail 1) -ne 'PASS') { throw 'Missing self-test result' }
    $p = Start-Process -FilePath $exe -PassThru
    try {
        Start-Sleep -Seconds 3
        $p.Refresh()
        if ($p.HasExited -or !$p.Responding) { throw 'Application did not stay responsive' }
        Write-Output 'Interactive first launch remained responsive'
    } finally {
        if (!$p.HasExited) {
            [void]$p.CloseMainWindow()
            if (!$p.WaitForExit(4000)) { $p.Kill(); $p.WaitForExit() }
        }
    }
} finally {
    if (Test-Path $log) { Get-Content $log; Remove-Item $log }
    if (Test-Path "$base\Uninstall.exe") {
        Run-Checked "$base\Uninstall.exe" @('/S')
        for ($i = 0; $i -lt 50 -and (Test-Path $exe); $i++) { Start-Sleep -Milliseconds 200 }
        if (Test-Path $exe) { throw 'Uninstall left PinMark.exe behind' }
        Write-Output 'Uninstalled'
    }
}
