# --- WikiLife Winget & External Tools Manager ---
# Handles automated installation, PATH refresh, and verification of external CLI tools for all departments.

function global:wl-refresh-path {
    $machinePath = [System.Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath    = [System.Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path    = "$machinePath;$userPath"
}

function global:wl-winget-ensure {
    param(
        [Parameter(Mandatory=$true)][string]$PackageId,
        [Parameter(Mandatory=$true)][string]$CommandName
    )
    if (Get-Command $CommandName -ErrorAction SilentlyContinue) {
        Write-Host "[WINGET] '$CommandName' ($PackageId) is already installed and ready." -ForegroundColor Green
        return $true
    }

    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Host "[FAIL] 'winget' is not available on this system." -ForegroundColor Red
        if (Get-Command wl-log-incident -ErrorAction SilentlyContinue) {
            wl-log-incident -Source "wl_winget" -Status "WINGET_MISSING" -Target $PackageId -Message "winget CLI not found"
        }
        return $false
    }

    Write-Host "[WINGET] Installing '$PackageId' silently..." -ForegroundColor Cyan
    winget install --id $PackageId -e --silent --accept-package-agreements --accept-source-agreements
    wl-refresh-path

    if (Get-Command $CommandName -ErrorAction SilentlyContinue) {
        Write-Host "[PASS] Installed '$CommandName' ($PackageId) and refreshed session PATH." -ForegroundColor Green
        if (Get-Command wl-learn-record -ErrorAction SilentlyContinue) {
            wl-learn-record -Action "WINGET_INSTALL" -Status "PASS" -Details "Installed $PackageId ($CommandName)"
        }
        return $true
    } else {
        Write-Host "[FAIL] '$CommandName' still not detected in PATH after install." -ForegroundColor Red
        if (Get-Command wl-log-incident -ErrorAction SilentlyContinue) {
            wl-log-incident -Source "wl_winget" -Status "INSTALL_FAIL" -Target $PackageId -Message "Command $CommandName missing after winget"
        }
        return $false
    }
}

Set-Alias -Name winstall -Value wl-winget-ensure -Scope Global -Force