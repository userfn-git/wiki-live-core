# --- WikiLife Turbo Bridge: GitHub GraphQL + External jq + Managed Python/Rust Bridge ---

function global:wl-gh-graphql {
    param(
        [Parameter(Mandatory=$true)][string]$Query,
        [hashtable]$Variables = @{}
    )
    $payloadObj = @{ query = $Query }
    if ($Variables.Count -gt 0) { $payloadObj["variables"] = $Variables }
    $jsonBody = $payloadObj | ConvertTo-Json -Depth 10 -Compress

    if (Get-Command gh -ErrorAction SilentlyContinue) {
        return ($jsonBody | gh api graphql --input - | ConvertFrom-Json)
    } else {
        if (-not $env:GITHUB_TOKEN) {
            Write-Host "[FAIL] GraphQL requires 'gh' CLI or GITHUB_TOKEN env variable." -ForegroundColor Red
            return $null
        }
        $headers = @{ "Authorization" = "Bearer $($env:GITHUB_TOKEN)"; "User-Agent" = "WikiLife-Turbo-Bridge" }
        return (Invoke-RestMethod -Uri "https://api.github.com/graphql" -Method POST -Headers $headers -Body $jsonBody -ContentType "application/json")
    }
}

function global:wl-jq {
    param(
        [Parameter(Mandatory=$true)][string]$Filter,
        [Parameter(ValueFromPipeline=$true)][string]$JsonInput = "",
        [string]$FilePath = ""
    )
    $jqCmd = Get-Command jq -ErrorAction SilentlyContinue
    if ($jqCmd) {
        if ($FilePath) { return (& jq $Filter $FilePath) }
        else { return ($JsonInput | & jq $Filter) }
    } else {
        Write-Host "[INFO] External 'jq' not installed yet (winget install jqlang.jq). Falling back to PowerShell ETS." -ForegroundColor Yellow
        $raw = if ($FilePath) { Get-Content -Path $FilePath -Raw } else { $JsonInput }
        return ($raw | ConvertFrom-Json)
    }
}

function global:wl-heavy-bridge {
    param(
        [Parameter(Mandatory=$true)]$Data
    )
    $worker = "G:\userfn-git\repos\wiki-live-core\src\objects\wl_heavy_worker.py"
    if (-not (Test-Path $worker)) {
        Write-Host "[FAIL] Heavy worker missing: $worker" -ForegroundColor Red
        return $null
    }
    if (Get-Command wl-bridge-invoke -ErrorAction SilentlyContinue) {
        $out = wl-bridge-invoke -Command "python" -Arguments @($worker) -Payload $Data
    } else {
        $prev = $OutputEncoding
        $OutputEncoding = New-Object System.Text.UTF8Encoding $false
        try {
            $jsonIn = if ($Data -is [string]) { $Data } else { $Data | ConvertTo-Json -Depth 10 -Compress }
            $out = ($jsonIn | python $worker) -join "`n"
        } finally { $OutputEncoding = $prev }
    }
    if (-not $out) {
        Write-Host "[FAIL] Python<->Rust heavy bridge returned empty output." -ForegroundColor Red
        return $null
    }
    return ($out | ConvertFrom-Json)
}

Set-Alias -Name wgql    -Value wl-gh-graphql   -Scope Global -Force
Set-Alias -Name wjq     -Value wl-jq           -Scope Global -Force
Set-Alias -Name wbridge -Value wl-heavy-bridge -Scope Global -Force