# --- WikiLife <-> FN-Terminal Live Rust Bridge ---
# Syncs think_omni_map.json into fn-terminal's logs\fn_think_bridge.json (UTF-8 No BOM) for live Rust UI telemetry.

function global:wl-fnt-sync {
    param(
        [switch]$RunThinkFirst
    )
    $srcMap    = "G:\userfn-git\repos\wiki-live-core\logs\think_omni_map.json"
    $dstBridge = "D:\projects\fn-terminal\logs\fn_think_bridge.json"
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false

    if ($RunThinkFirst -and (Get-Command wl-think -ErrorAction SilentlyContinue)) {
        wl-think | Out-Null
    }

    if (-not (Test-Path $srcMap)) {
        Write-Host "[FAIL] Source map missing: $srcMap (Run 'wthink' first)." -ForegroundColor Red
        return $false
    }

    $dstDir = Split-Path $dstBridge -Parent
    if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Path $dstDir -Force | Out-Null }

    $rawJson = Get-Content -Path $srcMap -Raw
    [System.IO.File]::WriteAllText($dstBridge, $rawJson, $utf8NoBom)

    if (Test-Path $dstBridge) {
        $check = Get-Content -Path $dstBridge -Raw | ConvertFrom-Json
        Write-Host "[PASS] Synced Omni-Think map -> fn_think_bridge.json (Departments: $($check.departments.total_modules), Projects: $($check.projects.Count))." -ForegroundColor Green
        if (Get-Command wl-learn-record -ErrorAction SilentlyContinue) {
            wl-learn-record -Action "FNT_BRIDGE_SYNC" -Status "PASS" -Details "Synced to $dstBridge" | Out-Null
        }
        return $true
    } else {
        Write-Host "[FAIL] Failed to write $dstBridge." -ForegroundColor Red
        return $false
    }
}

Set-Alias -Name wfnt -Value wl-fnt-sync -Scope Global -Force