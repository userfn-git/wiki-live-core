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

# --- WikiLife Provisioner & Auto-Heal Layer (Pure JSON v2.0) ---

function global:wl-log-incident {
    param(
        [Parameter(Mandatory=$true)][string]$Source,
        [Parameter(Mandatory=$true)][string]$Status,
        [Parameter(Mandatory=$true)][string]$Target,
        [Parameter(Mandatory=$true)][string]$Message
    )
    $logDir  = "G:\userfn-git\repos\wiki-live-core\logs"
    $logFile = Join-Path $logDir "incidents.json"
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

    $list = New-Object System.Collections.ArrayList
    if (Test-Path $logFile) {
        try {
            $existing = Read-WikiJsonEntries -Path $logFile -FallbackKey 'incidents'
            if ($existing.incidents) { $list.AddRange(@($existing.incidents)) }
        } catch {}
    }

    $entry = [ordered]@{
        timestamp = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        source    = $Source
        status    = $Status
        target    = $Target
        message   = $Message
    }
    [void]$list.Add($entry)

    $doc = [ordered]@{
        schema_version  = "2.0"
        format          = "json"
        updated_at      = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        total_incidents = $list.Count
        incidents       = @($list)
    } | ConvertTo-Json -Depth 6

    [System.IO.File]::WriteAllText($logFile, $doc, $utf8NoBom)
}

function global:wl-ensure-file {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [string]$DefaultContent = ""
    )
    $parent = Split-Path -Path $Path -Parent
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
        Write-Host "[CREATED] Missing folder: $parent" -ForegroundColor Yellow
        wl-log-incident -Source "wl_provisioner" -Status "CREATED_DIR" -Target $parent -Message "Auto-created missing directory"
    }
    if (-not (Test-Path $Path)) {
        $utf8NoBom = New-Object System.Text.UTF8Encoding $false
        [System.IO.File]::WriteAllText($Path, $DefaultContent, $utf8NoBom)
        Write-Host "[CREATED] Missing file (UTF-8 No BOM): $Path" -ForegroundColor Yellow
        wl-log-incident -Source "wl_provisioner" -Status "CREATED_FILE" -Target $Path -Message "Auto-created missing file"
        return $true
    }
    return $false
}

function global:wl-heal-all {
    $manifestPath = "G:\userfn-git\repos\wiki-live-core\src\bridge\bridge_manifest.json"
    if (-not (Test-Path $manifestPath)) {
        Write-Host "[FAIL] Bridge manifest missing: $manifestPath" -ForegroundColor Red
        return $false
    }
    $m = Get-Content -Path $manifestPath -Raw | ConvertFrom-Json
    Write-Host "`n[PROVISIONER] Checking and auto-creating any missing endpoints..." -ForegroundColor Cyan
    foreach ($prop in $m.endpoints.PSObject.Properties) {
        $path = $prop.Value
        if (-not (Test-Path $path)) {
            $stub = if ($path -match '\.json$') { "{}" } else { "# Auto-provisioned by WikiLife`n" }
            wl-ensure-file -Path $path -DefaultContent $stub | Out-Null
        }
    }
    wl-bridge-check
}