# --- WikiLife Scope & Gate Guard ---
# Turns Child-Scope & False-Green errors into permanent session protection.

function global:wl-verify {
    param(
        [Parameter(Mandatory=$true)]
        [string[]]$CommandNames
    )
    $allOk = $true
    foreach ($cmd in $CommandNames) {
        $found = Get-Command -Name $cmd -ErrorAction SilentlyContinue
        if ($found) {
            Write-Host "[PASS] '$cmd' is active in Global/Session scope." -ForegroundColor Green
        } else {
            Write-Host "[FAIL] '$cmd' is NOT exposed to the current session (Scope Trap or Missing)." -ForegroundColor Red
            $allOk = $false
        }
    }
    return $allOk
}

function global:wl-reload {
    $p = "C:\Dev\core\terminals\config\master_profile.ps1"
    if (-not (Test-Path $p)) {
        Write-Host "[FAIL] Profile not found: $p" -ForegroundColor Red
        return $false
    }
    . $p
    Write-Host "[INFO] Reloaded master_profile.ps1 into current session." -ForegroundColor Yellow
    $wlCmds = (Get-Command -Name "wl-*" -CommandType Function -ErrorAction SilentlyContinue).Name
    if ($wlCmds) {
        Write-Host "[DONE] Active WikiLife commands: $($wlCmds -join ', ')" -ForegroundColor Green
        return $true
    } else {
        Write-Host "[FAIL] No wl-* functions detected after reload." -ForegroundColor Red
        return $false
    }
}
