# --- WikiLife Build Department (Integrated with Provisioner & Bridge) ---
# Handles project compilation (Rust/Cargo), auto-heals missing files first, and verifies bridges.

function global:wl-build-rust {
    param(
        [string]$RustPath = "G:\userfn-git\repos\wiki-live-core\docs\RUST"
    )
    if (-not (Test-Path (Join-Path $RustPath "Cargo.toml"))) {
        Write-Host "[FAIL] Cargo.toml not found at $RustPath" -ForegroundColor Red
        if (Get-Command wl-log-incident -ErrorAction SilentlyContinue) {
            wl-log-incident -Source "wl_builder" -Status "BUILD_FAIL" -Target $RustPath -Message "Cargo.toml missing"
        }
        return $false
    }

    Write-Host "`n[BUILDER] Compiling Rust project at $RustPath..." -ForegroundColor Cyan
    Push-Location $RustPath
    try {
        cargo build
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[FAIL] Rust cargo build failed (Exit Code: $LASTEXITCODE)." -ForegroundColor Red
            if (Get-Command wl-log-incident -ErrorAction SilentlyContinue) {
                wl-log-incident -Source "wl_builder" -Status "BUILD_FAIL" -Target $RustPath -Message "ExitCode=$LASTEXITCODE"
            }
            return $false
        }
        if (Get-Command wl-learn-record -ErrorAction SilentlyContinue) {
            wl-learn-record -Action "BUILD_RUST" -Status "PASS" -Details "Built $RustPath cleanly"
        }
        Write-Host "[PASS] Rust project built cleanly." -ForegroundColor Green
        return $true
    }
    finally {
        Pop-Location
    }
}

function global:wl-build-all {
    Write-Host "`n================ WIKILIFE BUILD PIPELINE ================" -ForegroundColor Cyan

    # 1. Link with Provisioner (Ensure all files/folders exist first)
    if (Get-Command wl-heal-all -ErrorAction SilentlyContinue) {
        Write-Host "[BUILDER -> PROVISIONER] Running pre-build heal check..." -ForegroundColor Cyan
        wl-heal-all | Out-Null
    }

    # 2. Execute Rust Build
    $rustOk = wl-build-rust
    if (-not $rustOk) { return $false }

    # 3. Link with Bridge & Verify Python<->Rust live connection
    if (Get-Command wl-heavy-bridge -ErrorAction SilentlyContinue) {
        $res = wl-heavy-bridge -Data @{ source = "wl_builder"; verified = $true }
        if ($res -and $res.rust_bridge.status -eq "OK") {
            Write-Host "[PASS] Bridge verified live Rust binary: $($res.rust_bridge.binary)" -ForegroundColor Green
            Write-Host "=========================================================" -ForegroundColor Cyan
            Write-Host "[DONE] Full Build Pipeline (Provisioner -> Builder -> Bridge) succeeded!" -ForegroundColor Green
            return $true
        } else {
            Write-Host "[FAIL] Rust built, but bridge reported: $($res.rust_bridge.status)" -ForegroundColor Red
            return $false
        }
    }
    return $true
}

Set-Alias -Name wbuild -Value wl-build-all -Scope Global -Force