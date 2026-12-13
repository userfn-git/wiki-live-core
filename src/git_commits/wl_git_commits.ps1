# --- WikiLife Universal Git Commit & Uncommitted Manager ---
# Scans all Git repositories under D:\projects\*, reports uncommitted files, and auto-commits cleanly.

function global:wl-git-uncommitted {
    param(
        [string]$ProjectsRoot = "D:\projects"
    )
    Write-Host "`n================ WIKILIFE UNCOMMITTED SCANNER ================" -ForegroundColor Cyan
    $summary = @()
    $dirs = Get-ChildItem -Path $ProjectsRoot -Directory -ErrorAction SilentlyContinue

    foreach ($d in $dirs) {
        if (-not (Test-Path (Join-Path $d.FullName ".git"))) { continue }
        Push-Location $d.FullName
        try {
            $branch = (git rev-parse --abbrev-ref HEAD 2>$null).Trim()
            $dirty  = @(git status --porcelain 2>$null)
            $count  = $dirty.Count
            $color  = if ($count -eq 0) { "Green" } else { "Yellow" }
            Write-Host ("  [{0}] {1} (Branch: {2}) -> Uncommitted: {3}" -f $(if ($count -eq 0) { "CLEAN" } else { "DIRTY" }), $d.Name, $branch, $count) -ForegroundColor $color
            $summary += [PSCustomObject]@{ Project = $d.Name; Path = $d.FullName; Branch = $branch; Uncommitted = $count }
        } finally { Pop-Location }
    }
    Write-Host "==============================================================" -ForegroundColor Cyan
    return $summary
}

function global:wl-git-commit-all {
    param(
        [string]$ProjectsRoot = "D:\projects",
        [string]$Message = "chore(auto-commit): save uncommitted changes via WikiLife Git Commit Manager",
        [switch]$PushAfterCommit
    )
    Write-Host "`n================ WIKILIFE AUTO-COMMIT ENGINE =================" -ForegroundColor Cyan
    $dirs = Get-ChildItem -Path $ProjectsRoot -Directory -ErrorAction SilentlyContinue
    $committedCount = 0

    foreach ($d in $dirs) {
        if (-not (Test-Path (Join-Path $d.FullName ".git"))) { continue }
        Push-Location $d.FullName
        try {
            $dirty = @(git status --porcelain 2>$null)
            if ($dirty.Count -eq 0) { continue }

            # Format Gate protection for wiki-live-core
            if ($d.Name -eq "wiki-live-core" -and (Get-Command wl-format-audit -ErrorAction SilentlyContinue)) {
                if (-not (wl-format-audit | Select-Object -Last 1)) {
                    Write-Host "  [BLOCKED] $($d.Name): Format Gate rejected blocked files." -ForegroundColor Red
                    continue
                }
            }

            $branch = (git rev-parse --abbrev-ref HEAD 2>$null).Trim()
            Write-Host "  [COMMITTING] $($d.Name) ($branch) -> $($dirty.Count) file(s)..." -ForegroundColor Cyan
            git add -A
            git commit -m $Message | Out-Null

            if ($LASTEXITCODE -eq 0) {
                $committedCount++
                Write-Host "  [PASS] $($d.Name) committed cleanly." -ForegroundColor Green
                if (Get-Command wl-learn-record -ErrorAction SilentlyContinue) {
                    wl-learn-record -Action "AUTO_COMMIT" -Status "PASS" -Details "$($d.Name) ($branch): $($dirty.Count) files" | Out-Null
                }
                if ($PushAfterCommit -and (Get-Command wl-git-push -ErrorAction SilentlyContinue)) {
                    wl-git-push -RepoPath $d.FullName -Branch $branch | Out-Null
                }
            } else {
                Write-Host "  [FAIL] $($d.Name) commit failed (Exit Code: $LASTEXITCODE)." -ForegroundColor Red
            }
        } finally { Pop-Location }
    }

    Write-Host "==============================================================" -ForegroundColor Cyan
    Write-Host "[DONE] Auto-Commit finished. Projects committed: $committedCount" -ForegroundColor Green
}

Set-Alias -Name wdirty  -Value wl-git-uncommitted -Scope Global -Force
Set-Alias -Name wcommit -Value wl-git-commit-all  -Scope Global -Force