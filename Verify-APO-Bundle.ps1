[CmdletBinding()]
param(
    [switch]$SkipLiveBenchmark
)

$ErrorActionPreference = "Stop"
$BundleRoot = Split-Path -Parent $PSCommandPath
$ManifestPath = Join-Path $BundleRoot "manifest.json"

if (-not (Test-Path $ManifestPath)) {
    throw "manifest.json not found at $ManifestPath"
}

Write-Host "[CHECK 1/2] Verifying bundle SHA-256 integrity from manifest.json..." -ForegroundColor Cyan
$manifest = Get-Content -Path $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
$okCount = 0
$failCount = 0
foreach ($entry in $manifest.files) {
    $full = Join-Path $BundleRoot $entry.path
    if (-not (Test-Path $full)) {
        Write-Host "  [MISSING] $($entry.path)" -ForegroundColor Red
        $failCount++
        continue
    }
    $actual = (Get-FileHash -Path $full -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $entry.sha256.ToLowerInvariant()) {
        Write-Host "  [HASH MISMATCH] $($entry.path)" -ForegroundColor Red
        $failCount++
    } else {
        $okCount++
    }
}

if ($failCount -gt 0) {
    throw "Integrity verification failed: $failCount file(s) missing or corrupted."
}
Write-Host "  [PASS] All $okCount bundled files matched SHA-256." -ForegroundColor Green

if ($SkipLiveBenchmark) {
    exit 0
}

Write-Host "[CHECK 2/2] Checking installed Equalizer APO live DSP pipeline..." -ForegroundColor Cyan
$regPath = "HKLM:\SOFTWARE\EqualizerAPO"
if (-not (Test-Path $regPath)) {
    Write-Host "  [SKIP] Equalizer APO is not installed on this machine yet. Run Install-APO-Bundle.ps1 first." -ForegroundColor Yellow
    exit 0
}

$installDir = (Get-ItemProperty -Path $regPath).InstallPath
$benchExe = Join-Path $installDir "Benchmark.exe"
if (-not (Test-Path $benchExe)) {
    Write-Host "  [SKIP] Benchmark.exe not found in $installDir." -ForegroundColor Yellow
    exit 0
}

$inWav = Join-Path $env:TEMP "embcore_apo_verify_in.wav"
$outWav = Join-Path $env:TEMP "embcore_apo_verify_out.wav"
$logFile = Join-Path $env:TEMP "embcore_apo_verify.log"

$sr = 48000
$samples = $sr * 2
$channels = 2
$dataBytes = $samples * $channels * 2

$fs = [System.IO.File]::Create($inWav)
$bw = New-Object System.IO.BinaryWriter($fs)
try {
    $bw.Write([System.Text.Encoding]::ASCII.GetBytes("RIFF"))
    $bw.Write([int](36 + $dataBytes))
    $bw.Write([System.Text.Encoding]::ASCII.GetBytes("WAVEfmt "))
    $bw.Write([int]16)
    $bw.Write([int16]1)
    $bw.Write([int16]$channels)
    $bw.Write([int]$sr)
    $bw.Write([int]($sr * $channels * 2))
    $bw.Write([int16]($channels * 2))
    $bw.Write([int16]16)
    $bw.Write([System.Text.Encoding]::ASCII.GetBytes("data"))
    $bw.Write([int]$dataBytes)

    $twoPi = 2.0 * [Math]::PI
    for ($i = 0; $i -lt $samples; $i++) {
        $t = $i / [double]$sr
        $vL = 0.35 * [Math]::Sin($twoPi * 50.0 * $t) + 0.18 * [Math]::Sin($twoPi * 1000.0 * $t) + 0.10 * [Math]::Sin($twoPi * 6000.0 * $t)
        $vR = 0.35 * [Math]::Sin($twoPi * 50.0 * $t) + 0.18 * [Math]::Sin($twoPi * 1000.0 * $t) + 0.10 * [Math]::Sin($twoPi * 6030.0 * $t)
        $bw.Write([int16]([Math]::Round($vL * 32767.0)))
        $bw.Write([int16]([Math]::Round($vR * 32767.0)))
    }
} finally {
    $bw.Close()
    $fs.Close()
}

try {
    if (Test-Path $outWav) { Remove-Item $outWav -Force }
    if (Test-Path $logFile) { Remove-Item $logFile -Force }

    $p = Start-Process -FilePath $benchExe -ArgumentList "-i `"$inWav`" -o `"$outWav`" -v" -NoNewWindow -PassThru -RedirectStandardOutput $logFile -RedirectStandardError "$env:TEMP\embcore_apo_verify_err.log"
    $deadline = (Get-Date).AddSeconds(8)
    while ((Get-Date) -lt $deadline) {
        if ($p.HasExited) { break }
        if ((Test-Path $logFile) -and (Test-Path $outWav)) {
            $logTxt = Get-Content -Path $logFile -Raw -ErrorAction SilentlyContinue
            if ($logTxt -and ($logTxt -match "Unloaded library") -and ((Get-Item $outWav).Length -ge ((Get-Item $inWav).Length - 100))) {
                Start-Sleep -Milliseconds 150
                break
            }
        }
        Start-Sleep -Milliseconds 100
    }
    if (-not $p.HasExited) {
        $p.Kill()
        $p.WaitForExit()
    }

    $logContent = Get-Content -Path $logFile -Raw -ErrorAction SilentlyContinue
    if ($logContent -match "(?i)Error") {
        Write-Host $logContent -ForegroundColor Red
        throw "Benchmark.exe reported errors in DSP chain."
    }

    $bytes = [System.IO.File]::ReadAllBytes($outWav)
    $maxAbs = 0
    $clips = 0
    for ($off = 44; $off -lt ($bytes.Length - 1); $off += 2) {
        $s = [BitConverter]::ToInt16($bytes, $off)
        $a = if ($s -eq -32768) { 32768 } else { [Math]::Abs($s) }
        if ($a -gt $maxAbs) { $maxAbs = $a }
        if ($a -ge 32767) { $clips++ }
    }
    $peakDb = 20.0 * [Math]::Log10([Math]::Max($maxAbs / 32768.0, 1e-12))
    Write-Host ("  [PASS] Live APO Benchmark OK | Peak = {0:F2} dBFS | Clips = {1}" -f $peakDb, $clips) -ForegroundColor Green
} finally {
    foreach ($tmpFile in @($inWav, $outWav, $logFile, "$env:TEMP\embcore_apo_verify_err.log")) {
        if (Test-Path $tmpFile) { Remove-Item $tmpFile -Force -ErrorAction SilentlyContinue }
    }
}
