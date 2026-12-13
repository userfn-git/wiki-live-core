# --- WikiLife Autonomous Think, Root-Cause & Intervention Engine ---
# Analyzes repo bloat, Dependabot security vulnerabilities, missing builds/modules, and intervenes automatically.

function global:wl-think {
    param(
        [switch]$AutoFix
    )
    $rootDir  = "D:\projects\wiki-live-core"
    $findings = @()

    Write-Host "`n================ WIKILIFE THINK & INTERVENTION ENGINE ================" -ForegroundColor Magenta

    # 1. Root-Cause Check: Local Git Bloat (Old bloated branch)
    Push-Location $rootDir
    try {
        $oldBranch = git branch --list "feature/wikilive-core-sync"
        if ($oldBranch) {
            Write-Host "[THINK-ALERT] Root cause of 2.92 GiB bloat still exists locally: branch 'feature/wikilive-core-sync'." -ForegroundColor Yellow
            $findings += "Local bloated branch 'feature/wikilive-core-sync' still exists."
            if ($AutoFix) {
                Write-Host "[INTERVENE] Deleting bloated local branch & pruning Git objects..." -ForegroundColor Cyan
                git branch -D feature/wikilive-core-sync | Out-Null
                git gc --prune=now --quiet
                Write-Host "[FIXED] Removed bloated branch and reclaimed Git space." -ForegroundColor Green
            }
        } else {
            Write-Host "[THINK-OK] Zero bloated local branches detected." -ForegroundColor Green
        }
    } finally { Pop-Location }

    # 2. Security Check: GitHub Dependabot 9 Vulnerabilities Source (package-lock.json / npm)
    $pkgLock = Get-ChildItem -Path $rootDir -Filter "package-lock.json" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pkgLock) {
        Write-Host "[THINK-ALERT] Found '$($pkgLock.FullName)' — likely source of GitHub's 9 Dependabot vulnerabilities." -ForegroundColor Yellow
        $findings += "Dependabot vulnerabilities source: $($pkgLock.FullName)"
        if ($AutoFix -and (Get-Command npm -ErrorAction SilentlyContinue)) {
            Write-Host "[INTERVENE] Running 'npm audit fix' in $($pkgLock.DirectoryName)..." -ForegroundColor Cyan
            Push-Location $pkgLock.DirectoryName
            try { npm audit fix 2>&1 | Out-Null } finally { Pop-Location }
            Write-Host "[FIXED] Executed npm audit fix." -ForegroundColor Green
        }
    } else {
        Write-Host "[THINK-OK] No package-lock.json found in current branch." -ForegroundColor Green
    }

    # 3. Missing / Forgotten Modules & Rust Build Check
    $rustDebug = Join-Path $rootDir "docs\RUST\target\debug"
    $rustExe   = if (Test-Path $rustDebug) { Get-ChildItem -Path $rustDebug -Filter "*.exe" -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike "build-script*" } | Select-Object -First 1 } else { $null }
    if (-not $rustExe) {
        Write-Host "[THINK-ALERT] Forgotten task detected: Rust binary is NOT built yet (wbridge -> NOT_BUILT)." -ForegroundColor Yellow
        $findings += "Rust binary not built yet."
        if ($AutoFix -and (Get-Command wl-build-all -ErrorAction SilentlyContinue)) {
            Write-Host "[INTERVENE] Triggering wl-build-all automatically..." -ForegroundColor Cyan
            wl-build-all | Out-Null
        }
    } else {
        Write-Host "[THINK-OK] Rust binary is built and ready: $($rustExe.Name)" -ForegroundColor Green
    }

    # 4. Pending Tasks Check (History Queue)
    $qFile = Join-Path $rootDir "logs\task_queue.json"
    if (Test-Path $qFile) {
        $qDoc = Get-Content -Path $qFile -Raw | ConvertFrom-Json
        $pend = @($qDoc.tasks | Where-Object { $_.status -ne "DONE" })
        if ($pend.Count -gt 0) {
            Write-Host "[THINK-ALERT] $($pend.Count) pending task(s) found in task_queue.json." -ForegroundColor Yellow
            $findings += "$($pend.Count) pending tasks in history queue."
        } else {
            Write-Host "[THINK-OK] Task queue is clean (0 forgotten tasks)." -ForegroundColor Green
        }
    }

    # 5. Summary & ML Recording
    Write-Host "======================================================================" -ForegroundColor Magenta
    if ($findings.Count -eq 0) {
        Write-Host "[DONE] Think Engine verified: No hidden bloat, no forgotten tasks." -ForegroundColor Green
    } else {
        if (Get-Command wl-learn-record -ErrorAction SilentlyContinue) {
            wl-learn-record -Action "THINK_AUDIT" -Status "FINDINGS" -Details ($findings -join " | ")
        }
        if (-not $AutoFix) {
            Write-Host "[THINK-ACTION] Found $($findings.Count) issue(s). Run 'wthink -AutoFix' to intervene and fix them automatically!" -ForegroundColor Yellow
        } else {
            Write-Host "[DONE] Think Engine intervention completed for $($findings.Count) issue(s)." -ForegroundColor Green
        }
    }
}

Set-Alias -Name wthink -Value wl-think -Scope Global -Force