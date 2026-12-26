# --- WikiLife Integration Bridge Layer ---
# Centralizes safe UTF-8 (No BOM) I/O, auto-healing BOM corruption, and link verification.

function global:wl-write-utf8 {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$Content
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
    Write-Host "[BRIDGE] Saved clean UTF-8 (No BOM): $Path" -ForegroundColor Green
}

function global:wl-bridge-check {
    param(
        [switch]$CheckOnly
    )
    $manifestPath = "G:\userfn-git\repos\wiki-live-core\src\bridge\bridge_manifest.json"
    if (-not (Test-Path $manifestPath)) {
        Write-Host "[FAIL] Bridge manifest missing: $manifestPath" -ForegroundColor Red
        return $false
    }

    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    $m = Get-Content -Path $manifestPath -Raw | ConvertFrom-Json
    $allOk = $true

    Write-Host "`n[BRIDGE] Running integration check (Auto-Fix BOM: $(-not $CheckOnly))..." -ForegroundColor Cyan
    foreach ($prop in $m.endpoints.PSObject.Properties) {
        $name = $prop.Name
        $path = $prop.Value

        if (-not (Test-Path $path)) {
            Write-Host "[FAIL] $name missing at: $path" -ForegroundColor Red
            $allOk = $false
            continue
        }

        if ($path -match '\.(json|py|ps1|toml|rs)$') {
            $bytes = [System.IO.File]::ReadAllBytes($path)
            $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)

            if ($hasBom) {
                if ($CheckOnly) {
                    Write-Host "[FAIL] $name has UTF-8 BOM: $path" -ForegroundColor Red
                    $allOk = $false
                    continue
                } else {
                    $cleanText = [System.IO.File]::ReadAllText($path)
                    [System.IO.File]::WriteAllText($path, $cleanText, $utf8NoBom)

                    $verifyBytes = [System.IO.File]::ReadAllBytes($path)
                    $stillHasBom = ($verifyBytes.Length -ge 3 -and $verifyBytes[0] -eq 0xEF -and $verifyBytes[1] -eq 0xBB -and $verifyBytes[2] -eq 0xBF)

                    if ($stillHasBom) {
                        Write-Host "[FAIL] Auto-fix failed for $name : $path" -ForegroundColor Red
                        $allOk = $false
                        continue
                    } else {
                        Write-Host "[FIXED] Stripped UTF-8 BOM from $name cleanly." -ForegroundColor Yellow
                        continue
                    }
                }
            }
        }
        Write-Host "[PASS] $name linked cleanly." -ForegroundColor Green
    }

    if ($allOk) {
        Write-Host "`n[DONE] All WikiLife bridge endpoints verified cleanly." -ForegroundColor Green
    } else {
        Write-Host "`n[FAIL] Integration issues detected. Fix red items above." -ForegroundColor Red
    }
    return $allOk
}