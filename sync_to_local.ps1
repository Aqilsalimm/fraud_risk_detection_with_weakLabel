$ErrorActionPreference = "Stop"

$src = "I:\My Drive\Documents\Yare-Yare\PUI-PT"
$dst = "C:\Projects\PUI-PT"

if (!(Test-Path $dst)) {
    New-Item -ItemType Directory -Path $dst -Force | Out-Null
}

# Mirror project to local NTFS drive so Docker Desktop bind-mounts work reliably.
# Excludes node_modules (installed in container), .git, huge crawler logs, and compiled view cache.
$xd = @("node_modules", ".git", "__pycache__")
$xf = @("*.log", "*.tmp")

Write-Host "Syncing $src -> $dst ..."
robocopy $src $dst /MIR /R:2 /W:1 /MT:8 /XD $xd /XF $xf /NFL /NDL /NP
$rc = $LASTEXITCODE
if ($rc -ge 8) {
    Write-Error "Robocopy failed with exit code $rc"
    exit $rc
}

# Ensure storage/logs/laravel.log exists and is writable
$logDir = Join-Path $dst "ews_dashboard\storage\logs"
if (!(Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logFile = Join-Path $logDir "laravel.log"
if (!(Test-Path $logFile)) { New-Item -ItemType File -Path $logFile -Force | Out-Null }

Write-Host "Sync completed successfully (robocopy exit code $rc)."

