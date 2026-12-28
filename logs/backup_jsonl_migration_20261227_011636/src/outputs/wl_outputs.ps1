# --- WikiLife Output Governance & Autonomous Fail-Handler Layer ---
# Unifies command outputs, intercepts any [FAIL], logs to JSON/ML, and triggers self-healing.

function global:wl-exec {
    param(
        [Parameter(Mandatory=$true)][string]$StepName,
        [Parameter(Mandatory=$true)][scriptblock]$Action,
        [switch]$AutoHealOnFail
    )
    Write-Host "`n[OUTPUT-GATE] >>> Running: $StepName" -ForegroundColor Cyan
    $global:LASTEXITCODE = 0
    $ok = $true
    $errMsg = ""

    try {
        $result = & $Action
        if ($result -is [bool] -and -not $result) { $ok = $false; $errMsg = "Returned False" }
        if ($LASTEXITCODE -ne 0) { $ok = $false; $errMsg = "ExitCode=$LASTEXITCODE" }
    }
    catch {
        $ok = $false
        $errMsg = $_.Exception.Message
    }

    if ($ok) {
        Write-Host "[PASS] $StepName completed cleanly." -ForegroundColor Green
        if (Get-Command wl-learn-record -ErrorAction SilentlyContinue) {
            wl-learn-record -Action $StepName -Status "PASS" -Details "Executed cleanly via wl-exec"
        }
        return [ordered]@{ step = $StepName; status = "PASS"; error = "" }
    }
    else {
        Write-Host "[FAIL] $StepName failed ($errMsg). Auto-handling failure..." -ForegroundColor Red
        if (Get-Command wl-log-incident -ErrorAction SilentlyContinue) {
            wl-log-incident -Source "wl_outputs" -Status "FAIL" -Target $StepName -Message $errMsg
        }
        if (Get-Command wl-learn-record -ErrorAction SilentlyContinue) {
            wl-learn-record -Action $StepName -Status "FAIL" -Details $errMsg
        }
        if ($AutoHealOnFail -and (Get-Command wl-heal-all -ErrorAction SilentlyContinue)) {
            Write-Host "[AUTO-HEAL] Triggering wl-heal-all automatically..." -ForegroundColor Yellow
            wl-heal-all | Out-Null
        }
        return [ordered]@{ step = $StepName; status = "FAIL"; error = $errMsg }
    }
}

function global:wl-run-suite {
    $reportPath = "G:\userfn-git\repos\wiki-live-core\logs\last_run_report.json"
    $utf8NoBom  = New-Object System.Text.UTF8Encoding $false
    $results    = @()

    $results += wl-exec -StepName "wl-link-all"     -Action { wl-link-all }     -AutoHealOnFail
    $results += wl-exec -StepName "wl-bridge-check" -Action { wl-bridge-check } -AutoHealOnFail
    $results += wl-exec -StepName "wl-git-sync"     -Action { wl-git-sync }

    $failed = @($results | Where-Object { $_.status -eq "FAIL" })
    $summary = [ordered]@{
        schema_version = "2.0"
        timestamp      = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        overall_status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
        total_steps    = $results.Count
        failed_count   = $failed.Count
        steps          = $results
    }

    [System.IO.File]::WriteAllText($reportPath, ($summary | ConvertTo-Json -Depth 6), $utf8NoBom)

    Write-Host "`n================ WIKILIFE OUTPUT REPORT ================" -ForegroundColor Cyan
    foreach ($r in $results) {
        $color = if ($r.status -eq "PASS") { "Green" } else { "Red" }
        Write-Host ("  [{0}] {1} {2}" -f $r.status, $r.step, $r.error) -ForegroundColor $color
    }
    Write-Host "  Report saved: $reportPath" -ForegroundColor Gray
    Write-Host "========================================================" -ForegroundColor Cyan

    if ($failed.Count -eq 0) {
        Write-Host "[DONE] Full WikiLife suite passed with zero failures." -ForegroundColor Green
        return $true
    } else {
        Write-Host "[FAIL] Suite finished with $($failed.Count) failure(s) - logged automatically." -ForegroundColor Red
        return $false
    }
}

Set-Alias -Name wsuite -Value wl-run-suite -Scope Global -Force
function global:wl-verify-all {
    $rootDir     = "G:\userfn-git\repos\wiki-live-core"
    $profilePath = "C:\Dev\core\terminals\config\master_profile.ps1"
    $reportPath  = Join-Path $rootDir "logs\last_run_report.json"
    $utf8NoBom   = New-Object System.Text.UTF8Encoding $false
    $results     = @()

    function _AddCheck($Name, $Passed, $Detail) {
        $status = if ($Passed) { "PASS" } else { "FAIL" }
        $color  = if ($Passed) { "Green" } else { "Red" }
        Write-Host ("[{0}] {1} -> {2}" -f $status, $Name, $Detail) -ForegroundColor $color
        return [ordered]@{ check = $Name; status = $status; detail = $Detail }
    }

    Write-Host "`n================ WIKILIFE FULL VERIFICATION ================" -ForegroundColor Cyan
    if (Test-Path $profilePath) {
        . $profilePath
        $results += _AddCheck "1. Master Profile" $true "Loaded into current session"
    } else {
        $results += _AddCheck "1. Master Profile" $false "Missing at $profilePath"
    }

    $cmds = @("wl-miri","wl-reload","wl-verify","wl-bridge-check","wl-heal-all","wl-format-check","wl-format-audit","wl-ml","wl-link-all","wl-git-sync","wl-run-suite","wl-verify-all","wl-git-push")
    $missing = @($cmds | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) })
    $results += _AddCheck "2. Scope & Commands" ($missing.Count -eq 0) $(if ($missing.Count -eq 0) { "All $($cmds.Count) wl-* active" } else { "Missing: $($missing -join ', ')" })

    $miriVer = cargo +nightly miri --version 2>$null
    $results += _AddCheck "3. Rust & Miri" ($LASTEXITCODE -eq 0 -and [bool]$miriVer) $(if ($miriVer) { $miriVer } else { "Not ready" })

    $fmtOk = if (Get-Command wl-format-audit -ErrorAction SilentlyContinue) { (wl-format-audit | Select-Object -Last 1) -eq $true } else { $false }
    $results += _AddCheck "4. Format Gate" $fmtOk "Strict format audit (No .jsonl)"

    $brOk = if (Get-Command wl-bridge-check -ErrorAction SilentlyContinue) { (wl-bridge-check -CheckOnly | Select-Object -Last 1) -eq $true } else { $false }
    $results += _AddCheck "5. Bridge & BOM" $brOk "All endpoints linked & UTF-8 No BOM"

    $jsonFiles = @("$rootDir\logs\incidents.json","$rootDir\logs\ml_learning_memory.json","$rootDir\logs\last_run_report.json")
    $badJson = @()
    foreach ($jf in $jsonFiles) {
        if (-not (Test-Path $jf)) { $badJson += "$(Split-Path $jf -Leaf) (Missing)"; continue }
        try { Get-Content $jf -Raw | ConvertFrom-Json | Out-Null } catch { $badJson += "$(Split-Path $jf -Leaf) (Invalid)" }
    }
    $results += _AddCheck "6. Pure JSON Logs" ($badJson.Count -eq 0) $(if ($badJson.Count -eq 0) { "All 3 JSON logs valid" } else { $badJson -join ", " })

    Push-Location $rootDir
    try {
        $branch = git rev-parse --abbrev-ref HEAD 2>$null
        $results += _AddCheck "7. Git Status" ($LASTEXITCODE -eq 0 -and [bool]$branch) "Branch: $branch"
    } finally { Pop-Location }

    $fails = @($results | Where-Object { $_.status -eq "FAIL" })
    $reportDoc = [ordered]@{
        schema_version = "2.0"
        timestamp      = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        overall_status = if ($fails.Count -eq 0) { "PASS" } else { "FAIL" }
        failed_count   = $fails.Count
        checks         = $results
    }
    [System.IO.File]::WriteAllText($reportPath, ($reportDoc | ConvertTo-Json -Depth 6), $utf8NoBom)

    Write-Host "============================================================" -ForegroundColor Cyan
    if ($fails.Count -eq 0) {
        Write-Host "[DONE] ALL 7 CHECKS PASSED! Report synced to last_run_report.json." -ForegroundColor Green
        return $true
    } else {
        $failSummary = ($fails | ForEach-Object { "[FAIL] $($_.check): $($_.detail)" }) -join "`n"
        $failSummary | Set-Clipboard
        Write-Host "[FAIL] $($fails.Count) check(s) failed. Saved to JSON & copied to Clipboard (Ctrl+V)." -ForegroundColor Red
        if (Get-Command wl-ml -ErrorAction SilentlyContinue) {
            Write-Host "
[AUTO-ML] Auto-invoking local Ollama (wl-ml) to analyze failures..." -ForegroundColor Magenta
            wl-ml "PATH03-BR07"
        }
        return $false
    }
}
Set-Alias -Name wcheck -Value wl-verify-all -Scope Global -Force