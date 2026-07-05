#Requires -RunAsAdministrator
#Requires -Version 5.1
<#
.SYNOPSIS
    Register Task Scheduler tasks that re-assert the Universal Screen ring color.

.DESCRIPTION
    Creates two tasks under the "UniversalScreenRingFix" task folder:

      1. "Universal Screen Ring Fix - Boot"
         Runs run_fix.ps1 at every boot, with a 90-second delay so USB has time
         to re-enumerate before we try to open the device.

      2. "Universal Screen Ring Fix - Wake"
         Runs run_fix.ps1 whenever Windows resumes from sleep, triggered by the
         System / Power-Troubleshooter / Event ID 1 log entry.

    Both tasks run as SYSTEM with highest privileges (required to open the USB
    device when L-Connect 3's driver may have it locked).

.NOTES
    Run this script once as Administrator, from the project directory.
    Re-running overwrites existing tasks (-Force).
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# NOTE: L-Connect 3's own installer already creates a "\LianLi\" task folder
# (containing its own autostart task, "L-Connect 3") -- using that same name
# here collided with it (CreateFolder failed with "already exists" because
# GetFolder's existence check errored out for an unrelated reason first).
# Use a distinct name so we never touch the vendor's folder/tasks.
$TASK_FOLDER  = 'UniversalScreenRingFix'
$FIX_SCRIPT   = Join-Path $PSScriptRoot 'run_fix.ps1'

if (-not (Test-Path $FIX_SCRIPT)) {
    throw "run_fix.ps1 not found at $FIX_SCRIPT"
}

$ACTION_ARGS = "-NonInteractive -ExecutionPolicy Bypass -File `"$FIX_SCRIPT`""

# Ensure the task subfolder exists. Try to create it directly and ignore the
# "already exists" case, rather than probing with GetFolder first -- that
# probe/create pattern breaks if GetFolder throws for a reason other than
# "not found".
#
# NOTE: ITaskFolder.GetFolder() rejects a trailing backslash (throws
# "invalid name syntax", 0x8007007B) -- only use $taskFolderPath (no
# trailing slash) for API calls. $taskPath (with trailing slash) is kept
# purely for human-readable log messages.
$taskFolderPath = "\$TASK_FOLDER"
$taskPath = "$taskFolderPath\"
$schedSvc  = New-Object -ComObject 'Schedule.Service'
$schedSvc.Connect()
$rootFolder = $schedSvc.GetFolder('\')
try {
    $null = $rootFolder.CreateFolder($TASK_FOLDER)
    Write-Host "Created task folder: $taskPath"
} catch {
    Write-Host "Task folder $taskPath already exists, reusing it"
}

# ── Helper: register a task from an XML string ────────────────────────────────
function Register-TaskFromXml {
    param([string]$Name, [string]$Xml)
    $folder = $schedSvc.GetFolder($taskFolderPath)
    # TASK_CREATE_OR_UPDATE = 6, TASK_LOGON_SERVICE_ACCOUNT = 5
    $folder.RegisterTask($Name, $Xml, 6, 'SYSTEM', $null, 5, $null) | Out-Null
    Write-Host "Registered: $taskPath$Name"
}

# ── Task 1: Boot trigger with 90-second delay ─────────────────────────────────
$bootXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Re-assert Universal Screen LED ring color after boot (waits 90 s for USB to settle)</Description>
  </RegistrationInfo>
  <Triggers>
    <BootTrigger>
      <Delay>PT1M30S</Delay>
    </BootTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell.exe</Command>
      <Arguments>$ACTION_ARGS</Arguments>
    </Exec>
  </Actions>
</Task>
"@

# ── Task 2: Wake-from-sleep event trigger ─────────────────────────────────────
# Source: System / Microsoft-Windows-Power-Troubleshooter / Event ID 1
# This fires the moment Windows logs the resume event.
$wakeSubscription = '<QueryList><Query Id="0" Path="System">' +
    '<Select Path="System">*[System[Provider[@Name=''Microsoft-Windows-Power-Troubleshooter''] and EventID=1]]</Select>' +
    '</Query></QueryList>'

$wakeXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Re-assert Universal Screen LED ring color after wake from sleep</Description>
  </RegistrationInfo>
  <Triggers>
    <EventTrigger>
      <Subscription>$([System.Security.SecurityElement]::Escape($wakeSubscription))</Subscription>
    </EventTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell.exe</Command>
      <Arguments>$ACTION_ARGS</Arguments>
    </Exec>
  </Actions>
</Task>
"@

Register-TaskFromXml -Name 'Universal Screen Ring Fix - Boot' -Xml $bootXml
Register-TaskFromXml -Name 'Universal Screen Ring Fix - Wake' -Xml $wakeXml

Write-Host ''
Write-Host 'Done. Both tasks registered successfully.'
Write-Host "You can verify in Task Scheduler under: $taskPath"
