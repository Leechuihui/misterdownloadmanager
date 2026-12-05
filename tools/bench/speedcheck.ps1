# A/B speed check for one fault scenario, on the local lab server.
#
#   powershell -File tools/bench/speedcheck.ps1 -Label before -Faults "rate=4M&latency_ms=150"
#
# Times only; the file is fetched again each run from a fresh server.
param(
    [Parameter(Mandatory = $true)][string]$Label,
    [string]$Faults = '',
    [string]$Size = '100M',
    [int]$Runs = 3,
    [int]$Connections = 0,
    [int]$Port = 8099
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$exe = Join-Path $root 'target\release\misterdownloadmanager.exe'
$lab = Join-Path $root 'target\release\labserver.exe'
$out = Join-Path $root ('target\speedcheck-' + $Label)
New-Item -ItemType Directory -Force -Path $out | Out-Null

$log = Join-Path $out 'server.jsonl'
$labArgs = @('--bind', "127.0.0.1:$Port", '--log-file', $log)
if ($Faults) { $labArgs += @('--faults', $Faults) }
$server = Start-Process -FilePath $lab -PassThru -WindowStyle Hidden -ArgumentList $labArgs
Start-Sleep -Milliseconds 900
$times = @()
try {
    for ($i = 1; $i -le $Runs; $i++) {
        $dir = Join-Path $out ("run$i")
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $url = "http://127.0.0.1:$Port/gen/$Size/f$i.bin"
        $cliArgs = @('--cli', 'get', $url, '-o', $dir)
        if ($Connections -gt 0) { $cliArgs += @('-c', $Connections) }
        $watch = [Diagnostics.Stopwatch]::StartNew()
        & $exe @cliArgs 2>&1 | Out-Null
        $watch.Stop()
        $file = Get-ChildItem $dir -File | Where-Object { $_.Length -gt 0 } | Select-Object -First 1
        $mb = if ($file) { $file.Length / 1MB } else { 0 }
        $secs = $watch.Elapsed.TotalSeconds
        $rate = if ($secs -gt 0) { $mb / $secs } else { 0 }
        $times += $secs
        Write-Output ("run {0}: {1:N2} s, {2:N1} MiB, {3:N2} MiB/s" -f $i, $secs, $mb, $rate)
        Remove-Item $dir -Recurse -Force
    }
}
finally {
    if ($server -and -not $server.HasExited) { Stop-Process -Id $server.Id -Force }
}
$sorted = @($times | Sort-Object)
$median = $sorted[[int][math]::Floor($sorted.Count / 2)]
Write-Output ("{0}: median {1:N2} s over {2} runs" -f $Label, $median, $Runs)
