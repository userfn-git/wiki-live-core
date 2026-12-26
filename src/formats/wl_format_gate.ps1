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

# --- WikiLife Format Governance Gate ---
# Accepts or rejects file formats during creation, build, or import.

function global:wl-format-check {
    param(
        [Parameter(Mandatory=$true)][string]$Path
    )
    $policyPath = "G:\userfn-git\repos\wiki-live-core\src\formats\format_policy.json"
    if (-not (Test-Path $policyPath)) {
        Write-Host "[FAIL] Format policy missing: $policyPath" -ForegroundColor Red
        return $false
    }
    $policy = Read-WikiJsonEntries -Path $policyPath -FallbackKey 'blocked_extensions'
    $ext = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()

    if ($policy.blocked_extensions -contains $ext) {
        Write-Host "[REJECT] Blocked format '$ext' -> $Path" -ForegroundColor Red
        if (Get-Command wl-log-incident -ErrorAction SilentlyContinue) {
            wl-log-incident -Source "wl_format_gate" -Status "REJECTED" -Target $Path -Message "Blocked extension: $ext"
        }
        return $false
    }
    if ($policy.allowed_extensions -contains $ext) {
        Write-Host "[ACCEPT] Valid format '$ext' -> $Path" -ForegroundColor Green
        return $true
    }

    Write-Host "[REJECT] Unregistered format '$ext' -> $Path" -ForegroundColor Yellow
    return $false
}

function global:wl-format-audit {
    $policyPath = "G:\userfn-git\repos\wiki-live-core\src\formats\format_policy.json"
    $policy = Read-WikiJsonEntries -Path $policyPath -FallbackKey 'blocked_extensions'
    $targets = @("G:\userfn-git\repos\wiki-live-core\src", "G:\userfn-git\repos\wiki-live-core\logs")
    $bad = @()

    Write-Host "`n[FORMAT-GATE] Auditing project folders for blocked formats..." -ForegroundColor Cyan
    foreach ($t in $targets) {
        if (Test-Path $t) {
            Get-ChildItem -Path $t -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
                $ext = $_.Extension.ToLowerInvariant()
                if ($policy.blocked_extensions -contains $ext) {
                    Write-Host "[FAIL] Blocked file found: $($_.FullName)" -ForegroundColor Red
                    $bad += $_.FullName
                }
            }
        }
    }
    if ($bad.Count -eq 0) {
        Write-Host "[PASS] Zero blocked formats found in src/ and logs/." -ForegroundColor Green
        return $true
    }
    return $false
}