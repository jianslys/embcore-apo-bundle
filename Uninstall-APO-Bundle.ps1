[CmdletBinding()]
param(
    [switch]$RemoveFiles,
    [switch]$Unattended
)

$ErrorActionPreference = "Stop"

$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "[INFO] Requesting Administrator privileges via UAC..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"")
    if ($RemoveFiles) { $argList += "-RemoveFiles" }
    if ($Unattended) { $argList += "-Unattended" }
    Start-Process -FilePath "powershell.exe" -ArgumentList $argList -Verb RunAs
    exit 0
}

$regPath = "HKLM:\SOFTWARE\EqualizerAPO"
$InstallDir = $null
if (Test-Path $regPath) {
    $InstallDir = (Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue).InstallPath
}

if (-not $InstallDir -or -not (Test-Path $InstallDir)) {
    Write-Host "[WARN] Equalizer APO InstallPath not found in registry." -ForegroundColor Yellow
} else {
    Write-Host "[INFO] Found Equalizer APO at: $InstallDir" -ForegroundColor Cyan
    $devSel = Join-Path $InstallDir "DeviceSelector.exe"
    if ((Test-Path $devSel) -and -not $Unattended) {
        Write-Host "[STEP 1/4] Launching DeviceSelector.exe -- please UNCHECK all devices, click Close, then wait..." -ForegroundColor Yellow
        Start-Process -FilePath $devSel -WorkingDirectory $InstallDir -Wait
    }
}

foreach ($procName in @("Editor", "DeviceSelector", "Benchmark", "VoicemeeterClient")) {
    Get-Process -Name $procName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Milliseconds 300

if ($InstallDir -and (Test-Path (Join-Path $InstallDir "EqualizerAPO.dll"))) {
    Write-Host "[STEP 2/4] Unregistering EqualizerAPO.dll COM classes..." -ForegroundColor Green
    $dllPath = Join-Path $InstallDir "EqualizerAPO.dll"
    Start-Process -FilePath "regsvr32.exe" -ArgumentList @("/s", "/u", "`"$dllPath`"") -Wait | Out-Null
}

Write-Host "[STEP 3/4] Removing registry entries and Start Menu shortcuts..." -ForegroundColor Green
Remove-Item -Path "HKLM:\SOFTWARE\EqualizerAPO" -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\EMBCORE_EqualizerAPO" -Recurse -Force -ErrorAction SilentlyContinue
$startDir = Join-Path $env:ProgramData "Microsoft\Windows\Start Menu\Programs\Equalizer APO 1.4.1"
if (Test-Path $startDir) {
    Remove-Item -Path $startDir -Recurse -Force -ErrorAction SilentlyContinue
}

if ($RemoveFiles -and $InstallDir -and (Test-Path $InstallDir)) {
    Write-Host "[STEP 4/4] Stopping Windows Audio briefly to delete $InstallDir..." -ForegroundColor Green
    $svc = Get-Service -Name "Audiosrv" -ErrorAction SilentlyContinue
    $wasRunning = ($svc -and $svc.Status -eq "Running")
    try {
        if ($wasRunning) {
            Stop-Service -Name "Audiosrv" -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 600
        }
        Remove-Item -Path $InstallDir -Recurse -Force
        Write-Host "  Deleted: $InstallDir" -ForegroundColor Gray
    } finally {
        if ($wasRunning) {
            Start-Service -Name "Audiosrv" -ErrorAction SilentlyContinue
        }
    }
} else {
    Write-Host "[STEP 4/4] Restarting Windows Audio service (files preserved; pass -RemoveFiles to delete folder)..." -ForegroundColor Gray
    Restart-Service -Name "Audiosrv" -Force -ErrorAction SilentlyContinue
}

Write-Host "[DONE] Uninstall completed cleanly." -ForegroundColor Green
