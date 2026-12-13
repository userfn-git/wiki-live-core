# --- WikiLife Autonomous Auto-Pilot & Alias Dispatcher ---
# Automatically detects required actions and executes the right WikiLife aliases without manual prompting.

function global:wl-autopilot {
    param(
        [switch]$SkipPush
    )
    Write-Host "`n================ WIKILIFE AUTO-PILOT ENGAGED ================" -ForegroundColor Magenta

    # 1. Auto-Link all departments first
    if (Get-Command wl-link-all -ErrorAction SilentlyContinue) {
        Write-Host "[AUTO-PILOT -> wlink] Syncing all modules & aliases..." -ForegroundColor Cyan
        wl-link-all | Out-Null
    }

    # 2. Auto-Detect & Execute wcommit if ANY project has uncommitted files
    if (Get-Command wl-git-uncommitted -ErrorAction SilentlyContinue) {
        $scan = wl-git-uncommitted | Where-Object { $_.Uncommitted -gt 0 }
        if ($scan -and $scan.Count -gt 0) {
            Write-Host "[AUTO-PILOT -> wcommit] Detected $($scan.Count) dirty project(s). Executing wcommit automatically..." -ForegroundColor Yellow
            wl-git-commit-all
        } else {
            Write-Host "[AUTO-PILOT] All projects are clean (0 uncommitted)." -ForegroundColor Green
        }
    }

    # 3. Auto-Execute Omni-Think Intervention (wthink -AutoFix)
    if (Get-Command wl-think -ErrorAction SilentlyContinue) {
        Write-Host "[AUTO-PILOT -> wthink] Running Omni-Think autonomous check & fix..." -ForegroundColor Cyan
        wl-think -AutoFix
    }

    # 3.5 Auto-Sync Live Omni-Map to fn-terminal (wfnt)
    if (Get-Command wl-fnt-sync -ErrorAction SilentlyContinue) {
        Write-Host "[AUTO-PILOT -> wfnt] Syncing live map to fn-terminal..." -ForegroundColor Cyan
        wl-fnt-sync | Out-Null
    }

    # 4. Auto-Save & Push wiki-live-core to GitHub (wsave)
    if (-not $SkipPush -and (Get-Command wl-auto-save -ErrorAction SilentlyContinue)) {
        Write-Host "[AUTO-PILOT -> wsave] Pushing clean updates to GitHub..." -ForegroundColor Cyan
        wl-auto-save -Message "chore(autopilot): autonomous commit, think-fix & sync"
    }

    Write-Host "=============================================================" -ForegroundColor Magenta
    Write-Host "[DONE] Auto-Pilot cycle finished cleanly! Zero manual aliases needed." -ForegroundColor Green
}

Set-Alias -Name wauto -Value wl-autopilot -Scope Global -Force