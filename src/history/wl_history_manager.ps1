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

# --- WikiLife History, Context & Deferred-Task Queue Manager ---
# Tracks pending/interrupted foundational tasks so error-fixing never drops core goals.

function global:wl-task-init {
    $qFile = "G:\userfn-git\repos\wiki-live-core\logs\task_queue.json"
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    if (-not (Test-Path $qFile)) {
        $doc = [ordered]@{
            schema_version = "2.0"
            updated_at     = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
            tasks          = @()
        } | ConvertTo-Json -Depth 6
        [System.IO.File]::WriteAllText($qFile, $doc, $utf8NoBom)
    }
}

function global:wl-task-set {
    param(
        [Parameter(Mandatory=$true)][string]$Id,
        [Parameter(Mandatory=$true)][string]$Title,
        [ValidateSet("PENDING","DONE","BLOCKED")]
        [string]$Status = "PENDING",
        [string]$Note = ""
    )
    wl-task-init
    $qFile     = "G:\userfn-git\repos\wiki-live-core\logs\task_queue.json"
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    $doc = Read-WikiJsonEntries -Path $qFile -FallbackKey 'tasks'
    $list      = New-Object System.Collections.ArrayList
    if ($doc.tasks) { $list.AddRange(@($doc.tasks)) }

    $existing = $list | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    if ($existing) {
        $existing.title      = $Title
        $existing.status     = $Status
        $existing.note       = $Note
        $existing.updated_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
    } else {
        [void]$list.Add([ordered]@{
            id         = $Id
            title      = $Title
            status     = $Status
            note       = $Note
            updated_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        })
    }

    $outDoc = [ordered]@{
        schema_version = "2.0"
        updated_at     = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        tasks          = @($list)
    } | ConvertTo-Json -Depth 6
    [System.IO.File]::WriteAllText($qFile, $outDoc, $utf8NoBom)
}

function global:wl-task-pending {
    wl-task-init
    $qFile = "G:\userfn-git\repos\wiki-live-core\logs\task_queue.json"
    $doc = Read-WikiJsonEntries -Path $qFile -FallbackKey 'tasks'
    $pend  = @($doc.tasks | Where-Object { $_.status -ne "DONE" })

    Write-Host "`n================ WIKILIFE HISTORY & TASK QUEUE ================" -ForegroundColor Cyan
    if ($pend.Count -eq 0) {
        Write-Host "[PASS] Zero pending/dropped tasks! All foundational tasks are DONE." -ForegroundColor Green
    } else {
        foreach ($t in $pend) {
            Write-Host ("  [{0}] {1}: {2} ({3})" -f $t.status, $t.id, $t.title, $t.note) -ForegroundColor Yellow
        }
    }
    Write-Host "===============================================================" -ForegroundColor Cyan
}

Set-Alias -Name whist -Value wl-task-pending -Scope Global -Force