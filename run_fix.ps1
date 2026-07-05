#Requires -Version 5.1
<#
.SYNOPSIS
    Set the Universal Screen LED ring color, handling L-Connect 3 conflicts.

.DESCRIPTION
    Stops L-Connect 3 if it is holding the USB device open, sends the target
    RGB color via set_color.py (or the compiled set_color.exe), then restarts
    L-Connect 3 if it was stopped.  Intended to be called by Task Scheduler on
    boot and on wake-from-sleep.

.NOTES
    Edit the CONFIG section below to match your machine before first use.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'   # log errors, but keep going

# ── CONFIG ───────────────────────────────────────────────────────────────────
# RGB values to apply (white, matching the fans/AIO sync color)
[int]$R = 255
[int]$G = 255
[int]$B = 255

# L-Connect 3 runs as two Windows services (confirmed via Get-Service), not
# just a UI process -- the UI can be closed while these keep running and
# holding the USB device open:
#   LConnectService        (L-Connect Service)          -- owns the USB device
#   LConnectServiceWatcher  (L-Connect Service Watcher)  -- restarts the above
#                                                            if it stops
# The watcher must be stopped BEFORE the service, or it will just relaunch
# it out from under us. Restart in the reverse order.
$LCONNECT_WATCHER_SVC = 'LConnectServiceWatcher'
$LCONNECT_SERVICE_SVC = 'LConnectService'

# Log file location (appended on each run; safe to delete at any time)
$LOG_FILE = "$env:TEMP\universal_screen_ring_fix.log"
# ─────────────────────────────────────────────────────────────────────────────

function Write-Log {
    param([string]$Message, [switch]$Error)
    $ts   = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "$ts  $Message"
    Add-Content -LiteralPath $LOG_FILE -Value $line -ErrorAction SilentlyContinue
    if ($Error) { Write-Error $Message } else { Write-Host $line }
}

# Resolve the color-setter binary: prefer compiled .exe, fall back to the
# project's uv venv running set_color.py directly (there is no system-wide
# `python` on PATH -- see .venv\, created via `uv venv`).
$EXE    = Join-Path $PSScriptRoot 'dist\set_color.exe'
$PY     = Join-Path $PSScriptRoot 'set_color.py'
$VENVPY = Join-Path $PSScriptRoot '.venv\Scripts\python.exe'

if (Test-Path $EXE) {
    $command = $EXE
    $useExe  = $true
} elseif ((Test-Path $PY) -and (Test-Path $VENVPY)) {
    $command = $VENVPY
    $useExe  = $false
} else {
    Write-Log "ERROR: Neither dist\set_color.exe nor .venv\Scripts\python.exe + set_color.py found in $PSScriptRoot" -Error
    exit 1
}

Write-Log "ring_fix: start  target=($R,$G,$B)  cmd=$command"

# ── Stop L-Connect 3's services if they are running ──────────────────────────
# Stop the watcher first so it doesn't relaunch the service while we work.
$watcherSvc = Get-Service -Name $LCONNECT_WATCHER_SVC -ErrorAction SilentlyContinue
$serviceSvc = Get-Service -Name $LCONNECT_SERVICE_SVC -ErrorAction SilentlyContinue
$stoppedWatcher = $false
$stoppedService = $false

if ($watcherSvc -and $watcherSvc.Status -eq 'Running') {
    Write-Log "Stopping service $LCONNECT_WATCHER_SVC"
    Stop-Service -Name $LCONNECT_WATCHER_SVC -Force -ErrorAction SilentlyContinue
    $stoppedWatcher = $true
}
if ($serviceSvc -and $serviceSvc.Status -eq 'Running') {
    Write-Log "Stopping service $LCONNECT_SERVICE_SVC"
    Stop-Service -Name $LCONNECT_SERVICE_SVC -Force -ErrorAction SilentlyContinue
    $stoppedService = $true
    Start-Sleep -Seconds 3   # give the USB device time to be released
}

# ── Send the color ────────────────────────────────────────────────────────────
try {
    if ($useExe) {
        $output = & $command $R $G $B 2>&1
    } else {
        $output = & $command $PY $R $G $B 2>&1
    }
    Write-Log "set_color: $output"
} catch {
    Write-Log "ERROR running set_color: $_" -Error
}

# ── Restart L-Connect 3's services if we stopped them (reverse order) ────────
if ($stoppedService) {
    Write-Log "Starting service $LCONNECT_SERVICE_SVC"
    Start-Service -Name $LCONNECT_SERVICE_SVC -ErrorAction SilentlyContinue
}
if ($stoppedWatcher) {
    Write-Log "Starting service $LCONNECT_WATCHER_SVC"
    Start-Service -Name $LCONNECT_WATCHER_SVC -ErrorAction SilentlyContinue
}

Write-Log "ring_fix: done"
