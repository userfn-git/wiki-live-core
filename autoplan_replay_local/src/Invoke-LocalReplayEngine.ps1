param(
    [string[]]$WatchPaths = @(
        $(if ($env:FN_RL_TAGAME) { Join-Path $env:FN_RL_TAGAME "DemosEpic" } else { "C:\Users\Administrator\Documents\My Games\Rocket League\TAGame\DemosEpic" }),
        "D:\terminals\data\RL_Telemetry\archived_replays",
        "D:\terminals\data\RL_Telemetry\replays\wikilive_inbox",
        "D:\terminals\data\RL_Telemetry\replays"
    ),
    [string]$RrrocketPath = "D:\Tools\rrrocket\rrrocket.exe",
    [string]$ReplayId = ""
)

$root = "D:\projects\wiki-live-core\autoplan_replay_local"
$outDir = Join-Path $root "out"
$cacheDir = Join-Path $root "cache"
$logDir = Join-Path $root "logs"
$parserPy = Join-Path $root "src\parse_replay_local.py"
New-Item -ItemType Directory -Path $outDir, $cacheDir, $logDir -Force | Out-Null

$logFile = Join-Path $logDir ("engine_" + (Get-Date -Format "yyyyMMdd") + ".log")
$stamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")

function Write-Log([string]$msg) {
    Add-Content -Path $logFile -Value "[$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))] $msg" -Encoding UTF8
}

$pyCmd = Get-Command python -ErrorAction SilentlyContinue
if (-not $pyCmd) { $pyCmd = Get-Command py -ErrorAction SilentlyContinue }

$existingPaths = $WatchPaths | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
$files = @()

foreach ($p in $existingPaths) {
    $found = Get-ChildItem -LiteralPath $p -Filter "*.replay" -Recurse -Force -File -ErrorAction SilentlyContinue
    if ($found) { $files += $found }
}

$files = $files | Sort-Object FullName -Unique
if ($ReplayId) {
    $files = $files | Where-Object { $_.BaseName -like "*$ReplayId*" }
}

if (-not $files -or $files.Count -eq 0) {
    Write-Log "NO_REPLAY_FOUND id='$ReplayId' checked_paths='$($existingPaths -join ';')'"
    [PSCustomObject]@{
        Timestamp    = $stamp
        Status       = "NO_REPLAY_FOUND"
        FilterId     = $ReplayId
        CheckedPaths = ($existingPaths -join " | ")
        OutDir       = $outDir
        LogFile      = $logFile
    } | Format-List
    exit 0
}

foreach ($f in $files) {
    if ($pyCmd -and (Test-Path -LiteralPath $parserPy)) {
        $pyOut = & $pyCmd.Source $parserPy $f.FullName $outDir 2>&1
        $pyOut | Out-File -FilePath (Join-Path $cacheDir ($f.BaseName + "_parser.log")) -Encoding UTF8
    }

    if (Test-Path -LiteralPath $RrrocketPath) {
        $rrrOut = & $RrrocketPath $f.FullName 2>&1
        $rrrOut | Out-File -FilePath (Join-Path $cacheDir ($f.BaseName + "_rrrocket.txt")) -Encoding UTF8
    }

    Write-Log "PARSED file='$($f.Name)' size=$($f.Length) source='$($f.FullName)' out='$outDir'"
}

Get-ChildItem -LiteralPath $outDir -Filter "*.parsed.json" |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 20 Name, Length, LastWriteTime
