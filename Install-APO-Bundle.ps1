[CmdletBinding()]
param(
    [string]$InstallDir = "",
    [ValidateSet("Full", "PresetsOnly")]
    [string]$Mode = "Full",
    [switch]$NoDeviceSelector,
    [switch]$NoEditor,
    [switch]$Unattended
)

$ErrorActionPreference = "Stop"

$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "[INFO] Requesting Administrator privileges via UAC..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-Mode", $Mode)
    if ($InstallDir) { $argList += @("-InstallDir", "`"$InstallDir`"") }
    if ($NoDeviceSelector) { $argList += "-NoDeviceSelector" }
    if ($NoEditor) { $argList += "-NoEditor" }
    if ($Unattended) { $argList += "-Unattended" }
    Start-Process -FilePath "powershell.exe" -ArgumentList $argList -Verb RunAs
    exit 0
}

$BundleRoot = Split-Path -Parent $PSCommandPath
$PayloadDir = Join-Path $BundleRoot "payload"
if (-not (Test-Path (Join-Path $PayloadDir "EqualizerAPO.dll"))) {
    throw "Payload missing: $PayloadDir\EqualizerAPO.dll not found. Keep this script next to the payload folder."
}

$regPath = "HKLM:\SOFTWARE\EqualizerAPO"
$existingInstall = $null
$existingConfig = $null
if (Test-Path $regPath) {
    $props = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue
    $existingInstall = $props.InstallPath
    $existingConfig = $props.ConfigPath
}

if ($Mode -eq "PresetsOnly") {
    if (-not $InstallDir) {
        if ($existingInstall) {
            $InstallDir = $existingInstall
        } else {
            throw "PresetsOnly mode selected, but no existing Equalizer APO installation found in registry. Run with -Mode Full instead."
        }
    }
    $ConfigDir = if ($existingConfig -and (Test-Path $existingConfig)) { $existingConfig } else { Join-Path $InstallDir "config" }
} else {
    if (-not $InstallDir) {
        if ($existingInstall) {
            $InstallDir = $existingInstall
        } else {
            $InstallDir = "C:\Program Files\EqualizerAPO"
        }
    }
    $ConfigDir = Join-Path $InstallDir "config"
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  EMBCORE Equalizer APO 1.4.1 Distributable Installer" -ForegroundColor Cyan
Write-Host "  Mode       : $Mode" -ForegroundColor Cyan
Write-Host "  InstallDir : $InstallDir" -ForegroundColor Cyan
Write-Host "  ConfigDir  : $ConfigDir" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

foreach ($procName in @("Editor", "DeviceSelector", "Benchmark", "VoicemeeterClient")) {
    Get-Process -Name $procName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Milliseconds 300

function Copy-TreeClean {
    param([string]$Source, [string]$Destination)
    if (-not (Test-Path $Destination)) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    }
    Copy-Item -Path (Join-Path $Source "*") -Destination $Destination -Recurse -Force
}

$audioStopped = $false
try {
    if ($Mode -eq "Full") {
        $targetDll = Join-Path $InstallDir "EqualizerAPO.dll"
        if (Test-Path $targetDll) {
            $svc = Get-Service -Name "Audiosrv" -ErrorAction SilentlyContinue
            if ($svc -and $svc.Status -eq "Running") {
                Write-Host "[STEP 1/5] Pausing Windows Audio service to update EqualizerAPO.dll..." -ForegroundColor Gray
                Stop-Service -Name "Audiosrv" -Force -ErrorAction SilentlyContinue
                $audioStopped = $true
                Start-Sleep -Milliseconds 600
            }
        }

        Write-Host "[STEP 1/5] Copying Equalizer APO 1.4.1 core binaries & Qt6 runtime..." -ForegroundColor Green
        if (-not (Test-Path $InstallDir)) {
            New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
        }
        Get-ChildItem -Path $PayloadDir -File | ForEach-Object {
            Copy-Item -Path $_.FullName -Destination (Join-Path $InstallDir $_.Name) -Force
        }
        Copy-TreeClean -Source (Join-Path $PayloadDir "qt") -Destination (Join-Path $InstallDir "qt")
    }

    Write-Host "[STEP 2/5] Deploying ReaJS + ReaXcomp + EMBCORE JSFX engines..." -ForegroundColor Green
    $targetVst = Join-Path $InstallDir "VSTPlugins"
    Copy-TreeClean -Source (Join-Path $PayloadDir "VSTPlugins") -Destination $targetVst

    Write-Host "[STEP 3/5] Deploying excursion-safe presets to $ConfigDir..." -ForegroundColor Green
    if (-not (Test-Path $ConfigDir)) {
        New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null
    }
    Copy-Item -Path (Join-Path $PayloadDir "config\1_melodic_deep.txt") -Destination (Join-Path $ConfigDir "1_melodic_deep.txt") -Force
    Copy-Item -Path (Join-Path $PayloadDir "config\4_deep.txt") -Destination (Join-Path $ConfigDir "4_deep.txt") -Force

    $targetMainCfg = Join-Path $ConfigDir "config.txt"
    if (Test-Path $targetMainCfg) {
        $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
        $bak = Join-Path $ConfigDir ("config.backup_" + $stamp + ".txt")
        Copy-Item -Path $targetMainCfg -Destination $bak -Force
        Write-Host "  [BACKUP] Existing config.txt saved to $bak" -ForegroundColor Yellow
    }
    Copy-Item -Path (Join-Path $PayloadDir "config\config.txt") -Destination $targetMainCfg -Force

    if ($Mode -eq "Full") {
        Write-Host "[STEP 4/5] Configuring audiodg.exe ACLs and registering COM APO..." -ForegroundColor Green
        & icacls.exe "$InstallDir" /grant "*S-1-5-32-545:(OI)(CI)RX" /grant "*S-1-5-19:(OI)(CI)RX" /grant "*S-1-15-2-1:(OI)(CI)RX" /Q | Out-Null
        & icacls.exe "$ConfigDir" /grant "*S-1-5-32-545:(OI)(CI)M" /Q | Out-Null

        New-Item -Path $regPath -Force | Out-Null
        Set-ItemProperty -Path $regPath -Name "InstallPath" -Value $InstallDir -Type String
        Set-ItemProperty -Path $regPath -Name "ConfigPath" -Value $ConfigDir -Type String
        Set-ItemProperty -Path $regPath -Name "EnableTrace" -Value "false" -Type String
        Set-ItemProperty -Path $regPath -Name "Start Menu Folder" -Value "Equalizer APO 1.4.1" -Type String

        $dllPath = Join-Path $InstallDir "EqualizerAPO.dll"
        $regProc = Start-Process -FilePath "regsvr32.exe" -ArgumentList @("/s", "`"$dllPath`"") -Wait -PassThru
        if ($regProc.ExitCode -ne 0) {
            throw "regsvr32 failed with exit code $($regProc.ExitCode) for $dllPath"
        }

        foreach ($clsid in @("{EACD2258-FCAC-4FF4-B36D-419E924A6D79}", "{EC1CC9CE-FAED-4822-828A-82A81A6F018F}")) {
            $inproc = "HKLM:\SOFTWARE\Classes\CLSID\$clsid\InprocServer32"
            if (-not (Test-Path $inproc)) {
                throw "COM registration verification failed: $inproc not found."
            }
        }

        $uninstKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\EMBCORE_EqualizerAPO"
        New-Item -Path $uninstKey -Force | Out-Null
        Set-ItemProperty -Path $uninstKey -Name "DisplayName" -Value "Equalizer APO 1.4.1 (EMBCORE Audio Bundle)" -Type String
        Set-ItemProperty -Path $uninstKey -Name "DisplayVersion" -Value "1.4.1-embcore-20261230" -Type String
        Set-ItemProperty -Path $uninstKey -Name "InstallLocation" -Value $InstallDir -Type String
        Set-ItemProperty -Path $uninstKey -Name "Publisher" -Value "Equalizer APO + EMBCORE DSP" -Type String

        $startDir = Join-Path $env:ProgramData "Microsoft\Windows\Start Menu\Programs\Equalizer APO 1.4.1"
        if (-not (Test-Path $startDir)) {
            New-Item -ItemType Directory -Path $startDir -Force | Out-Null
        }
        $wsh = New-Object -ComObject WScript.Shell
        foreach ($sc in @(
            @{ Name = "Configuration Editor.lnk"; Target = (Join-Path $InstallDir "Editor.exe") },
            @{ Name = "Device Selector.lnk"; Target = (Join-Path $InstallDir "DeviceSelector.exe") }
        )) {
            $lnk = $wsh.CreateShortcut((Join-Path $startDir $sc.Name))
            $lnk.TargetPath = $sc.Target
            $lnk.WorkingDirectory = $InstallDir
            $lnk.Save()
        }
    }
} finally {
    if ($audioStopped) {
        Write-Host "[INFO] Restarting Windows Audio service..." -ForegroundColor Gray
        Start-Service -Name "Audiosrv" -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 600
    }
}

Write-Host "[STEP 5/5] Deployment complete!" -ForegroundColor Green
Write-Host "  Active preset : 4_deep.txt (switchable to 1_melodic_deep.txt in Editor)" -ForegroundColor White
Write-Host "  Tip           : Set Windows Playback Device to 24-bit / 48000 Hz and disable Exclusive Mode." -ForegroundColor White

if ($Mode -eq "Full" -and -not $NoDeviceSelector -and -not $Unattended) {
    Write-Host ""
    Write-Host "[NEXT] Launching DeviceSelector.exe -- check your playback device(s) and close the window to continue." -ForegroundColor Cyan
    Start-Process -FilePath (Join-Path $InstallDir "DeviceSelector.exe") -WorkingDirectory $InstallDir -Wait
    Write-Host "[INFO] Restarting Windows Audio service so APO attaches immediately..." -ForegroundColor Gray
    Restart-Service -Name "Audiosrv" -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
}

if (-not $NoEditor -and -not $Unattended) {
    Start-Process -FilePath (Join-Path $InstallDir "Editor.exe") -WorkingDirectory $InstallDir
}

Write-Host "[DONE] All finished." -ForegroundColor Green
