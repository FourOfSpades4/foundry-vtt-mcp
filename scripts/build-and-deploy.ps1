<#
.SYNOPSIS
  Build the Foundry MCP Bridge (server bundles + module) and deploy it into the
  installed app, with a timestamped backup and post-deploy verification.

.DESCRIPTION
  Mirrors the manual loop documented in docs/BUILD_AND_RUN.md (sections 3-4):
    1. Prepend the bundled Node to PATH (node/npm are not system-wide).
    2. tsc build (shared + module + server) and esbuild server bundles.
    3. Back up the currently-installed files (timestamped).
    4. Copy new artifacts over the install.
    5. Verify the new code actually landed.

  After this runs you still must:
    - Fully QUIT Claude Desktop (tray -> Quit) and reopen it.
    - Reload the Foundry world (or hard-refresh the tab).
  See docs/BUILD_AND_RUN.md section 4 ("Activate the changes").

.PARAMETER SkipBuild
  Deploy the existing dist/ artifacts without rebuilding.

.PARAMETER NoBackup
  Skip the timestamped backup (not recommended).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\build-and-deploy.ps1
#>
[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [switch]$NoBackup
)

$ErrorActionPreference = 'Stop'

# --- Paths (from docs/BUILD_AND_RUN.md section 6) ----------------------------
$nodeDir = "C:\Users\burke\AppData\Local\FoundryMCPServer"
$repo    = Split-Path -Parent $PSScriptRoot   # scripts/ -> repo root
$srvDist = "C:\Users\burke\AppData\Local\FoundryMCPServer\foundry-mcp-server\packages\mcp-server\dist"
$modDist = "C:\Users\burke\AppData\Local\FoundryVTT\Data\modules\foundry-mcp-bridge\dist"
$bak     = "C:\Users\burke\foundry-mcp-backup-$(Get-Date -Format yyyyMMdd-HHmmss)"

function Write-Step($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }

# --- 0. Sanity checks -------------------------------------------------------
if (-not (Test-Path "$nodeDir\node.exe")) {
    throw "Bundled Node not found at $nodeDir\node.exe. Is FoundryMCPServer installed?"
}
if (-not (Test-Path $srvDist)) {
    throw "Installed server dist not found: $srvDist`nDeploy target missing - is the app installed?"
}
if (-not (Test-Path $modDist)) {
    throw "Installed module dist not found: $modDist`nDeploy target missing - is the Foundry module installed?"
}

# Bundled Node onto PATH for this session.
$env:Path = "$nodeDir;" + $env:Path
Write-Host "Using Node: $((& "$nodeDir\node.exe" --version))"
Write-Host "Repo root : $repo"

# --- 1. Build ---------------------------------------------------------------
if ($SkipBuild) {
    Write-Step "Skipping build (-SkipBuild)"
} else {
    Push-Location $repo
    try {
        Write-Step "Building shared + module + server (tsc)"
        npm run build
        if ($LASTEXITCODE -ne 0) { throw "npm run build failed (exit $LASTEXITCODE)" }

        Write-Step "Building self-contained server bundles (esbuild)"
        npm run build:bundle -w "@foundry-mcp/server"
        if ($LASTEXITCODE -ne 0) { throw "npm run build:bundle failed (exit $LASTEXITCODE)" }
    } finally {
        Pop-Location
    }
}

# Confirm build outputs exist before we touch the install.
$serverBundle = "$repo\packages\mcp-server\dist\index.bundle.cjs"
$backendBundle = "$repo\packages\mcp-server\dist\backend.bundle.cjs"
foreach ($f in @($serverBundle, $backendBundle)) {
    if (-not (Test-Path $f)) { throw "Expected build output missing: $f" }
}
if (-not (Get-ChildItem "$repo\packages\foundry-module\dist\*.js" -ErrorAction SilentlyContinue)) {
    throw "No module JS found in $repo\packages\foundry-module\dist"
}

# --- 2. Backup --------------------------------------------------------------
if ($NoBackup) {
    Write-Step "Skipping backup (-NoBackup)"
} else {
    Write-Step "Backing up current install -> $bak"
    New-Item -ItemType Directory -Force "$bak\server", "$bak\module" | Out-Null
    Copy-Item "$srvDist\index.cjs", "$srvDist\backend.bundle.cjs" "$bak\server\" -Force -ErrorAction SilentlyContinue
    Copy-Item "$modDist\*" "$bak\module\" -Recurse -Force
    Write-Host "Backup complete."
}

# --- 3. Deploy --------------------------------------------------------------
Write-Step "Deploying server bundles -> $srvDist"
Copy-Item $serverBundle  "$srvDist\index.cjs"           -Force
Copy-Item $serverBundle  "$srvDist\index.bundle.cjs"    -Force
Copy-Item $backendBundle "$srvDist\backend.bundle.cjs"  -Force

Write-Step "Deploying module -> $modDist"
Copy-Item "$repo\packages\foundry-module\dist\*.js"     "$modDist\" -Force
Copy-Item "$repo\packages\foundry-module\dist\*.js.map" "$modDist\" -Force -ErrorAction SilentlyContinue

# --- 4. Verify --------------------------------------------------------------
Write-Step "Verifying deployed code"
$okBackend = Select-String -Path "$srvDist\backend.bundle.cjs" -Pattern 'pf2e-create-npc' -SimpleMatch -Quiet
$okModule  = Select-String -Path "$modDist\queries.js"         -Pattern 'createPf2eNpc'   -SimpleMatch -Quiet
Write-Host ("  backend.bundle.cjs contains 'pf2e-create-npc' : {0}" -f $okBackend)
Write-Host ("  queries.js contains 'createPf2eNpc'           : {0}" -f $okModule)
if (-not $okBackend -or -not $okModule) {
    Write-Warning "Verification markers not found. The deploy may not reflect the latest PF2e changes."
}

# --- 5. Next steps ----------------------------------------------------------
Write-Step "Deploy complete"
if (-not $NoBackup) { Write-Host "Backup: $bak" }
Write-Host @"

To ACTIVATE the changes (see docs/BUILD_AND_RUN.md section 4):
  1. Quit Claude Desktop COMPLETELY (tray icon -> Quit), then reopen it.
  2. Reload the Foundry world (return to setup & relaunch, or hard-refresh the tab).
  3. Confirm 'Foundry MCP Bridge' is enabled and 'Allow Write Operations' is ON.

To ROLLBACK: copy files from the backup folder back over the install, then
quit/relaunch Claude Desktop and reload the world.
"@ -ForegroundColor Green
