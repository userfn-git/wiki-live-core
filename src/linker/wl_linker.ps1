function Read-WikiJsonEntries {
  param([string]$Path, [string]$FallbackKey = 'entries')
  if (-not (Test-Path -LiteralPath $Path)) { return @() }
  $raw = [System.IO.File]::ReadAllText($Path)
  if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
  $obj = $raw | ConvertFrom-Json
  if ($null -eq $obj) { return @() }
  if ($obj.PSObject.Properties.Match('entries').Count -gt 0 -and $null -ne $obj.entries) { return @($obj.entries) }
  if ($FallbackKey -and $obj.PSObject.Properties.Match($FallbackKey).Count -gt 0 -and $null -ne $obj.$FallbackKey) { return @($obj.$FallbackKey) }
  return @($obj)
}

# --- WikiLife Universal Linker, Git-Sync & ML Learning Layer ---

function global:wl-learn-record {
    param(
        [Parameter(Mandatory=$true)][string]$Action,
        [Parameter(Mandatory=$true)][string]$Status,
        [Parameter(Mandatory=$true)][string]$Details
    )
    $memPath   = "G:\userfn-git\repos\wiki-live-core\logs\ml_learning_memory.json"
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    $list      = New-Object System.Collections.ArrayList

    if (Test-Path $memPath) {
        try {
            $existing = Read-WikiJsonEntries -Path $memPath -FallbackKey 'events'
            if ($existing.events) { $list.AddRange(@($existing.events)) }
        } catch {}
    }

    [void]$list.Add([ordered]@{
        timestamp = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        action    = $Action
        status    = $Status
        details   = $Details
    })

    $doc = [ordered]@{
        schema_version = "2.0"
        format         = "json"
        updated_at     = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        total_events   = $list.Count
        events         = @($list)
    } | ConvertTo-Json -Depth 6

    [System.IO.File]::WriteAllText($memPath, $doc, $utf8NoBom)
}

function global:wl-link-all {
    $rootDir      = "G:\userfn-git\repos\wiki-live-core"
    $srcDir       = Join-Path $rootDir "src"
    $manifestPath = Join-Path $srcDir "bridge\bridge_manifest.json"
    $profilePath  = "C:\Dev\core\terminals\config\master_profile.ps1"
    $utf8NoBom    = New-Object System.Text.UTF8Encoding $false

    Write-Host "`n[LINKER] Auto-discovering & linking all WikiLife modules..." -ForegroundColor Cyan
    $modules = Get-ChildItem -Path $srcDir -Filter "wl_*.ps1" -Recurse -ErrorAction SilentlyContinue
    if (-not $modules) {
        Write-Host "[FAIL] No wl_*.ps1 modules found in $srcDir." -ForegroundColor Red
        return $false
    }

    $mObj = if (Test-Path $manifestPath) { Get-Content -Path $manifestPath -Raw | ConvertFrom-Json } else { $null }
    $profileRaw = Get-Content -Path $profilePath -Raw
    $linkedNames = @()

    foreach ($mod in $modules) {
        if (Get-Command wl-format-check -ErrorAction SilentlyContinue) {
            if (-not (wl-format-check $mod.FullName)) {
                wl-learn-record -Action "LINK_MODULE" -Status "REJECTED" -Details $mod.FullName
                continue
            }
        }
        . $mod.FullName
        $key = $mod.BaseName -replace '^wl_', ''
        $linkedNames += $key

        if ($mObj -and -not ($mObj.endpoints.PSObject.Properties.Name -contains $key)) {
            $mObj.endpoints | Add-Member -NotePropertyName $key -NotePropertyValue $mod.FullName
        }

        $hook = ". `"$($mod.FullName)`""
        if ($profileRaw -notmatch [regex]::Escape($hook)) {
            Add-Content -Path $profilePath -Value "`n$hook" -Encoding UTF8
            $profileRaw += "`n$hook"
        }
    }

    if ($mObj) {
        if (-not ($mObj.endpoints.PSObject.Properties.Name -contains "ml_learning_memory")) {
            $mObj.endpoints | Add-Member -NotePropertyName "ml_learning_memory" -NotePropertyValue "G:\userfn-git\repos\wiki-live-core\logs\ml_learning_memory.json"
        }
        [System.IO.File]::WriteAllText($manifestPath, ($mObj | ConvertTo-Json -Depth 5), $utf8NoBom)
    }

    Set-Alias -Name wlink -Value wl-link-all -Scope Global -Force
    Set-Alias -Name wsync -Value wl-git-sync -Scope Global -Force

    wl-learn-record -Action "LINK_ALL" -Status "PASS" -Details ("Linked modules: " + ($linkedNames -join ", "))
    Write-Host "[DONE] Linked $($linkedNames.Count) modules & refreshed aliases (wlink, wsync)." -ForegroundColor Green
    return $true
}

function global:wl-git-sync {
    param(
        [string]$Branch = "feature/wikilive-core-sync",
        [string]$Message = "chore(wikilive): sync guards, bridge, provisioner, formats, ml_router & linker"
    )
    $rootDir = "G:\userfn-git\repos\wiki-live-core"
    Write-Host "`n[LINKER-GIT] Running mandatory Format Gate audit before Git sync..." -ForegroundColor Cyan
    if (Get-Command wl-format-audit -ErrorAction SilentlyContinue) {
        if (-not (wl-format-audit)) {
            Write-Host "[FAIL] Git sync blocked: forbidden file formats detected." -ForegroundColor Red
            wl-learn-record -Action "GIT_SYNC" -Status "BLOCKED_FORMAT" -Details $Branch
            return $false
        }
    }

    Push-Location $rootDir
    try {
        git checkout -B $Branch
        git add src/ logs/
        $status = git status --porcelain
        if (-not $status) {
            Write-Host "[INFO] Nothing new to commit on branch '$Branch'." -ForegroundColor Yellow
            wl-learn-record -Action "GIT_SYNC" -Status "NO_CHANGES" -Details $Branch
            return $true
        }
        git commit -m $Message
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[FAIL] Git commit failed (Exit Code: $LASTEXITCODE)." -ForegroundColor Red
            wl-learn-record -Action "GIT_SYNC" -Status "FAIL" -Details "Commit error on $Branch"
            return $false
        }
        wl-learn-record -Action "GIT_SYNC" -Status "COMMITTED" -Details "$Branch -> $Message"
        Write-Host "[DONE] All departments safely committed to Git branch '$Branch'." -ForegroundColor Green
        return $true
    }
    finally {
        Pop-Location
    }
}