# --- WikiLife Unified Bridge Manager (Pipe & IPC Transport Governor) ---
# Enforces BOM-free UTF-8 across all live pipes (PowerShell <-> Python / Rust / jq / Ollama).

$global:OutputEncoding = New-Object System.Text.UTF8Encoding $false
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false

function global:wl-bridge-invoke {
    param(
        [Parameter(Mandatory=$true)][string]$Command,
        [string[]]$Arguments = @(),
        [Parameter(Mandatory=$true)]$Payload
    )
    $prevEnc = $OutputEncoding
    $OutputEncoding = New-Object System.Text.UTF8Encoding $false
    try {
        $jsonIn = if ($Payload -is [string]) { $Payload } else { $Payload | ConvertTo-Json -Depth 10 -Compress }
        $rawOut = $jsonIn | & $Command @Arguments
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[BRIDGE-FAIL] '$Command' exited with code $LASTEXITCODE." -ForegroundColor Red
            if (Get-Command wl-log-incident -ErrorAction SilentlyContinue) {
                wl-log-incident -Source "wl_bridge_manager" -Status "PIPE_FAIL" -Target $Command -Message "ExitCode=$LASTEXITCODE"
            }
            return $null
        }
        return ($rawOut -join "`n")
    }
    finally {
        $OutputEncoding = $prevEnc
    }
}

function global:wl-bridges-status {
    Write-Host "`n[BRIDGE-MGR] Live Pipe Encoding: $($OutputEncoding.EncodingName) (BOM Preamble Bytes: $($OutputEncoding.GetPreamble().Length))" -ForegroundColor Cyan
    if ($OutputEncoding.GetPreamble().Length -eq 0) {
        Write-Host "[PASS] Global pipe transport is 100% BOM-free." -ForegroundColor Green
        return $true
    } else {
        Write-Host "[FAIL] Pipe transport still emits BOM!" -ForegroundColor Red
        return $false
    }
}

Set-Alias -Name wbm -Value wl-bridges-status -Scope Global -Force