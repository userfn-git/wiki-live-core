param(
    [string]$WatchDir   = $(if ($env:FN_RL_TAGAME) { Join-Path $env:FN_RL_TAGAME "DemosEpic" } else { "C:\Users\Administrator\Documents\My Games\Rocket League\TAGame\DemosEpic" }),
    [string]$EngineDir  = "D:\projects\fn_physics_engine\replays",
    [string]$DesktopDir = "D:\projects\wiki-live-core\autoplan_replay_local\out",
    [string]$LogsDir    = "D:\projects\fn_physics_engine\logs"
)

$watcherScript = "D:\projects\fn_physics_engine\scripts\Watch-RLReplays-Safe.ps1"
$parserPy      = "D:\projects\wiki-live-core\autoplan_replay_local\src\parse_replay_local.py"
$outDir        = "D:\projects\wiki-live-core\autoplan_replay_local\out"
$logDir        = "D:\projects\wiki-live-core\autoplan_replay_local\logs"
New-Item -ItemType Directory -Path $EngineDir, $DesktopDir, $LogsDir, $outDir, $logDir -Force | Out-Null

$pyCmd = Get-Command python -ErrorAction SilentlyContinue
if (-not $pyCmd) { $pyCmd = Get-Command py -ErrorAction SilentlyContinue }

if ((Test-Path -LiteralPath $WatchDir) -and $pyCmd -and (Test-Path -LiteralPath $parserPy)) {
    Get-ChildItem -LiteralPath $WatchDir -Filter "*.replay" -File -ErrorAction SilentlyContinue | ForEach-Object {
        $existingJson = Join-Path $outDir ($_.BaseName + ".parsed.json")
        if (-not (Test-Path -LiteralPath $existingJson)) {
            & $pyCmd.Source $parserPy $_.FullName $outDir | Out-Null
        }
    }
}

$alreadyRunning = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.Name -match "^(powershell|pwsh)\.exe$" -and $_.CommandLine -like "*Watch-RLReplays-Safe.ps1*"
}

if (-not $alreadyRunning -and (Test-Path -LiteralPath $watcherScript) -and (Test-Path -LiteralPath $WatchDir)) {
    $argList = @(
        "-NoProfile",
        "-WindowStyle", "Hidden",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$watcherScript`"",
        "-WatchDir", "`"$WatchDir`"",
        "-EngineDir", "`"$EngineDir`"",
        "-DesktopDir", "`"$DesktopDir`"",
        "-LogsDir", "`"$LogsDir`""
    ) -join " "
    Start-Process -FilePath "powershell.exe" -ArgumentList $argList -WindowStyle Hidden | Out-Null
}

[PSCustomObject]@{
    AutoPipelineReady = $true
    WatchDir          = $WatchDir
    JsonOutDir        = $outDir
    WatcherRunning    = [bool](Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like "*Watch-RLReplays-Safe.ps1*" })
} | Format-List
