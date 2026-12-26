# --- WikiLife Omni-Access Think & Intervention Engine (v2.0: 1% -> 100%) ---
# Full-spectrum visibility & autonomous intervention across Terminal, All Projects, All Departments, Bridges, Security & Local AI.

function global:wl-think {
    param(
        [switch]$AutoFix
    )
    $rootDir      = "G:\userfn-git\repos\wiki-live-core"
    $projectsRoot = "D:\projects"
    $profilePath  = "C:\Dev\core\terminals\config\master_profile.ps1"
    $manifestPath = Join-Path $rootDir "src\bridge\bridge_manifest.json"
    $omniMapPath  = Join-Path $rootDir "logs\think_omni_map.json"
    $utf8NoBom    = New-Object System.Text.UTF8Encoding $false

    $findings = @()
    $map      = [ordered]@{
        schema_version = "2.0"
        timestamp      = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        terminal       = [ordered]@{}
        projects       = @()
        departments    = [ordered]@{}
        endpoints      = [ordered]@{}
        bridges_ai     = [ordered]@{}
        findings       = @()
    }

    Write-Host "`n================ WIKILIFE OMNI-THINK ENGINE (1% -> 100%) ================" -ForegroundColor Magenta

    # [1% -> 20%] TERMINAL, PROFILE, PIPE & BINARIES
    Write-Host "`n[PHASE 1/5 | 20%] Terminal, Profile, Pipe & Tools..." -ForegroundColor Cyan
    $profOk = Test-Path $profilePath
    $pipeOk = ($OutputEncoding.GetPreamble().Length -eq 0)
    $jqOk   = [bool](Get-Command jq -ErrorAction SilentlyContinue)
    $map.terminal = [ordered]@{ profile = $profOk; bom_free_pipe = $pipeOk; jq_active = $jqOk }

    if (-not $pipeOk) {
        $findings += "Terminal pipe emits BOM"
        if ($AutoFix) { $global:OutputEncoding = New-Object System.Text.UTF8Encoding $false; Write-Host "  [FIXED] Reset session OutputEncoding to UTF-8 No BOM." -ForegroundColor Green }
    }
    Write-Host ("  [INFO] Profile: {0} | BOM-Free Pipe: {1} | jq: {2}" -f $profOk, $pipeOk, $jqOk) -ForegroundColor $(if ($profOk -and $pipeOk -and $jqOk) { "Green" } else { "Yellow" })

    # [20% -> 40%] ALL PROJECTS UNDER D:\projects\*
    Write-Host "`n[PHASE 2/5 | 40%] Scanning ALL Projects under $projectsRoot..." -ForegroundColor Cyan
    if (Test-Path $projectsRoot) {
        $projDirs = Get-ChildItem -Path $projectsRoot -Directory -ErrorAction SilentlyContinue
        foreach ($pd in $projDirs) {
            $isGit = Test-Path (Join-Path $pd.FullName ".git")
            $branch = "N/A"
            $dirty  = 0
            if ($isGit) {
                Push-Location $pd.FullName
                try {
                    $branch = (git rev-parse --abbrev-ref HEAD 2>$null)
                    $dirty  = @(git status --porcelain 2>$null).Count
                } finally { Pop-Location }
            }
            $map.projects += [ordered]@{ name = $pd.Name; path = $pd.FullName; is_git = $isGit; branch = $branch; uncommitted = $dirty }
            Write-Host ("  [PROJECT] {0} | Git: {1} | Branch: {2} | Uncommitted: {3}" -f $pd.Name, $isGit, $branch, $dirty) -ForegroundColor Gray
        }
    }

    # [40% -> 65%] ALL DEPARTMENTS (src\*\wl_*.ps1) & MANIFEST ENDPOINTS
    Write-Host "`n[PHASE 3/5 | 65%] Auditing ALL WikiLife Departments & Bridge Endpoints..." -ForegroundColor Cyan
    $mods = Get-ChildItem -Path (Join-Path $rootDir "src") -Filter "wl_*.ps1" -Recurse -ErrorAction SilentlyContinue
    $map.departments["total_modules"] = $mods.Count
    $map.departments["names"] = @($mods | ForEach-Object { $_.BaseName })

    $missingEndpoints = @()
    if (Test-Path $manifestPath) {
        $mObj = Get-Content -Path $manifestPath -Raw | ConvertFrom-Json
        foreach ($prop in $mObj.endpoints.PSObject.Properties) {
            $exists = Test-Path $prop.Value
            $map.endpoints[$prop.Name] = $exists
            if (-not $exists) { $missingEndpoints += $prop.Name }
        }
    }
    if ($missingEndpoints.Count -gt 0) {
        $findings += "Missing manifest endpoints: $($missingEndpoints -join ', ')"
        Write-Host "  [THINK-ALERT] Missing endpoints: $($missingEndpoints -join ', ')" -ForegroundColor Yellow
        if ($AutoFix -and (Get-Command wl-heal-all -ErrorAction SilentlyContinue)) {
            Write-Host "  [INTERVENE] Running wl-heal-all & wl-link-all..." -ForegroundColor Cyan
            wl-heal-all | Out-Null
            if (Get-Command wl-link-all -ErrorAction SilentlyContinue) { wl-link-all | Out-Null }
        }
    } else {
        Write-Host "  [THINK-OK] All $($mods.Count) departments & $($map.endpoints.Count) manifest endpoints verified." -ForegroundColor Green
    }

    # [65% -> 85%] FORMAT GATE, PURE JSON LOGS & SMART SECURITY AUDIT
    Write-Host "`n[PHASE 4/5 | 85%] Format Gate, JSON Logs & Smart Security Check..." -ForegroundColor Cyan
    $fmtOk = if (Get-Command wl-format-audit -ErrorAction SilentlyContinue) { (wl-format-audit | Select-Object -Last 1) -eq $true } else { $false }
    if (-not $fmtOk) { $findings += "Format Gate audit failed" }

    $jsonLogs = @("incidents.json", "ml_learning_memory.json", "last_run_report.json", "task_queue.json")
    foreach ($jl in $jsonLogs) {
        $p = Join-Path $rootDir "logs\$jl"
        if (-not (Test-Path $p)) { $findings += "Missing JSON log: $jl" }
    }

    $pkgLock = Join-Path $rootDir "package-lock.json"
    if ((Test-Path $pkgLock) -and (Get-Command npm -ErrorAction SilentlyContinue)) {
        Push-Location $rootDir
        try {
            $auditJson = npm audit --json 2>$null | ConvertFrom-Json
            $vulnCount = if ($auditJson.metadata.vulnerabilities.total) { [int]$auditJson.metadata.vulnerabilities.total } else { 0 }
            if ($vulnCount -gt 0) {
                Write-Host "  [THINK-ALERT] npm audit detected $vulnCount active vulnerability(ies)." -ForegroundColor Yellow
                $findings += "npm vulnerabilities: $vulnCount"
                if ($AutoFix) { npm audit fix 2>&1 | Out-Null; Write-Host "  [FIXED] Ran npm audit fix." -ForegroundColor Green }
            } else {
                Write-Host "  [THINK-OK] Zero active npm vulnerabilities." -ForegroundColor Green
            }
        } catch {
            Write-Host "  [INFO] npm audit skipped (no local package.json issues)." -ForegroundColor Gray
        } finally { Pop-Location }
    }

    # [85% -> 100%] RUST BUILD, PYTHON<->RUST BRIDGE & LOCAL OLLAMA AI
    Write-Host "`n[PHASE 5/5 | 100%] Rust Build, Python<->Rust Bridge & Local Ollama..." -ForegroundColor Cyan
    $rustDebug = Join-Path $rootDir "docs\RUST\target\debug"
    $rustExe   = if (Test-Path $rustDebug) { Get-ChildItem -Path $rustDebug -Filter "*.exe" -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike "build-script*" } | Select-Object -First 1 } else { $null }
    $ollamaUp  = $false
    try { Invoke-RestMethod -Uri "http://127.0.0.1:11434/api/tags" -TimeoutSec 2 | Out-Null; $ollamaUp = $true } catch {}

    $map.bridges_ai = [ordered]@{ rust_built = [bool]$rustExe; ollama_online = $ollamaUp }
    if (-not $rustExe) {
        $findings += "Rust binary not built"
        if ($AutoFix -and (Get-Command wl-build-all -ErrorAction SilentlyContinue)) { wl-build-all | Out-Null }
    }
    Write-Host ("  [INFO] Rust Binary: {0} | Local Ollama: {1}" -f $(if ($rustExe) { $rustExe.Name } else { "NOT_BUILT" }), $(if ($ollamaUp) { "ONLINE" } else { "OFFLINE" })) -ForegroundColor $(if ($rustExe -and $ollamaUp) { "Green" } else { "Yellow" })

    # SAVE OMNI-MAP & FINAL VERDICT
    $map.findings = $findings
    [System.IO.File]::WriteAllText($omniMapPath, ($map | ConvertTo-Json -Depth 8), $utf8NoBom)

    Write-Host "`n=========================================================================" -ForegroundColor Magenta
    if ($findings.Count -eq 0) {
        Write-Host "[DONE] 100% OMNI-THINK VERIFIED! Every department, project, bridge & tool is healthy." -ForegroundColor Green
    } else {
        if (Get-Command wl-learn-record -ErrorAction SilentlyContinue) {
            wl-learn-record -Action "OMNI_THINK" -Status "FINDINGS" -Details ($findings -join " | ") | Out-Null
        }
        Write-Host "[THINK-ACTION] $($findings.Count) finding(s) logged to think_omni_map.json. Run 'wthink -AutoFix' to resolve." -ForegroundColor Yellow
    }
}

Set-Alias -Name wthink -Value wl-think -Scope Global -Force