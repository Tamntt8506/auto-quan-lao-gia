$ErrorActionPreference = 'Stop'

$rootDir = $PSScriptRoot
$port = 8787
$healthUrl = "http://127.0.0.1:$port/api/health"

function Test-CloudHealth {
  try {
    $tcp = New-Object System.Net.Sockets.TcpClient
    $iar = $tcp.BeginConnect('127.0.0.1', $port, $null, $null)
    if (-not $iar.AsyncWaitHandle.WaitOne(250, $false)) {
      $tcp.Close()
      return $false
    }
    $tcp.EndConnect($iar)
    $tcp.Close()
    $res = Invoke-WebRequest -UseBasicParsing $healthUrl -TimeoutSec 2 -ErrorAction Stop
    return ($res.StatusCode -eq 200)
  } catch {
    return $false
  }
}

if (Test-CloudHealth) {
  Write-Output "TLQLG Cloud Server is already running on port $port."
  exit 0
}

$dartCmd = Get-Command dart -ErrorAction SilentlyContinue
if ($dartCmd) {
  $dartExe = $dartCmd.Source
} elseif (Test-Path 'C:\src\flutter\bin\dart.bat') {
  $dartExe = 'C:\src\flutter\bin\dart.bat'
} elseif ($env:FLUTTER_HOME -and (Test-Path (Join-Path $env:FLUTTER_HOME 'bin\dart.bat'))) {
  $dartExe = Join-Path $env:FLUTTER_HOME 'bin\dart.bat'
} else {
  Write-Error "Could not locate dart executable (neither in PATH nor at C:\src\flutter\bin\dart.bat)."
  exit 1
}

$dataDir = Join-Path $rootDir 'data'
if (-not (Test-Path $dataDir)) {
  New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
}
$logPath = Join-Path $dataDir 'server.log'

# Wrap the entire command in outer quotes so cmd.exe /c preserves inner quotes around paths.
$cmdArg = "/c `"`"$dartExe`" run bin\server.dart --host=0.0.0.0 --port=$port >> `"$logPath`" 2>&1`""
Start-Process -FilePath 'cmd.exe' `
  -ArgumentList $cmdArg `
  -WorkingDirectory $rootDir `
  -WindowStyle Hidden | Out-Null

$started = $false
$deadline = (Get-Date).AddSeconds(5)
while ((Get-Date) -lt $deadline) {
  if (Test-CloudHealth) {
    $started = $true
    break
  }
  Start-Sleep -Milliseconds 300
}

if (-not $started) {
  Write-Error "TLQLG Cloud Server failed to start listening on port $port within 5s. Check $logPath."
  exit 1
}

Write-Output "TLQLG Cloud Server started in background on port $port (log: $logPath)."
exit 0
