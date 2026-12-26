# --- WikiLife Universal GitHub Origin Publisher ---
# Pushes any branch (or all branches) of any Git project to 'origin' with safety gates & ML logging.

function global:wl-git-push {
    param(
        [string]$RepoPath = (Get-Location).Path,
        [string]$Branch = "",
        [switch]$AllBranches
    )
    if (-not (Test-Path $RepoPath)) {
        Write-Host "[FAIL] Repo path not found: $RepoPath" -ForegroundColor Red
        return $false
    }

    Push-Location $RepoPath
    try {
        $isGit = git rev-parse --is-inside-work-tree 2>$null
        if ($LASTEXITCODE -ne 0 -or $isGit -ne "true") {
            Write-Host "[FAIL] Not a valid Git repository: $RepoPath" -ForegroundColor Red
            return $false
        }

        if ($RepoPath -like "*wiki-live-core*" -and (Get-Command wl-format-audit -ErrorAction SilentlyContinue)) {
            if (-not (wl-format-audit)) {
                Write-Host "[FAIL] Push blocked by Format Gate (forbidden files detected)." -ForegroundColor Red
                return $false
            }
        }

        $remoteUrl = git remote get-url origin 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $remoteUrl) {
            Write-Host "[FAIL] No 'origin' remote configured in $RepoPath." -ForegroundColor Red
            return $false
        }

        if ($AllBranches) {
            Write-Host "`n[GIT-PUB] Pushing ALL branches to origin ($remoteUrl)..." -ForegroundColor Cyan
            git push origin --all
            $targetLabel = "--all"
        } else {
            $targetBranch = if ($Branch) { $Branch } else { (git rev-parse --abbrev-ref HEAD 2>$null).Trim() }
            Write-Host "`n[GIT-PUB] Pushing branch '$targetBranch' to origin ($remoteUrl)..." -ForegroundColor Cyan
            git push -u origin $targetBranch
            $targetLabel = $targetBranch
        }

        if ($LASTEXITCODE -ne 0) {
            Write-Host "[FAIL] Git push failed for '$targetLabel' (Exit Code: $LASTEXITCODE)." -ForegroundColor Red
            if (Get-Command wl-log-incident -ErrorAction SilentlyContinue) {
                wl-log-incident -Source "wl_git_publisher" -Status "PUSH_FAIL" -Target "$RepoPath ($targetLabel)" -Message "ExitCode=$LASTEXITCODE"
            }
            return $false
        }

        if (Get-Command wl-learn-record -ErrorAction SilentlyContinue) {
            wl-learn-record -Action "GIT_PUSH" -Status "PASS" -Details "Pushed $targetLabel from $RepoPath to origin"
        }
        Write-Host "[DONE] Successfully pushed '$targetLabel' to GitHub origin." -ForegroundColor Green
        return $true
    }
    finally {
        Pop-Location
    }
}

Set-Alias -Name wpush -Value wl-git-push -Scope Global -Force
function global:wl-auto-save {
    param(
        [string]$Message = "chore(wikilive): auto-save departments, builds & updates",
        [string]$Branch  = "feature/wikilive-core-clean",
        [switch]$AllBranches
    )
    $rootDir = "G:\userfn-git\repos\wiki-live-core"
    Write-Host "`n================ WIKILIFE AUTO-SAVE & PUSH ================" -ForegroundColor Cyan

    if (Get-Command wl-link-all -ErrorAction SilentlyContinue) {
        wl-link-all | Out-Null
    }
    if (Get-Command wl-git-sync -ErrorAction SilentlyContinue) {
        $syncOk = wl-git-sync -Branch $Branch -Message $Message
        if (-not $syncOk) {
            Write-Host "[FAIL] Auto-save stopped at wl-git-sync." -ForegroundColor Red
            return $false
        }
    }
    $pushOk = if ($AllBranches) {
        wl-git-push -RepoPath $rootDir -AllBranches
    } else {
        wl-git-push -RepoPath $rootDir -Branch $Branch
    }

    if ($pushOk) {
        Write-Host "===========================================================" -ForegroundColor Cyan
        Write-Host "[DONE] Auto-Save & GitHub Push completed cleanly!" -ForegroundColor Green
        return $true
    }
    return $false
}

Set-Alias -Name wsave -Value wl-auto-save -Scope Global -Force