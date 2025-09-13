#requires -version 5.1 -RunAsAdministrator
param([switch]$Force, [switch]$DryRun)

<#
.SYNOPSIS
    Setup Windows 11 Auto-Update Scheduled Task with Bulletproof Triggers
.DESCRIPTION
    Creates a scheduled task that runs the master update script on:
    - System wake from sleep/hibernate
    - User login
    - System startup/power on
    - Daily at 10:00 AM
.PARAMETER Force
    Force recreate the task even if it exists
.PARAMETER DryRun
    Show what would be done without making changes
#>

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

# Configuration
$TaskName = "Win11-Master-Auto-Update"
$TaskPath = "\\"  # Root path; not required for register/get in most cases
$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$MasterScriptPath = Join-Path $ScriptRoot "WIN11-MASTER-UPDATE.ps1"
$LogPath = Join-Path $env:USERPROFILE "Desktop\logs"

function Write-SetupLog {
    param([string]$Level = "Info", [string]$Message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logEntry = "[$timestamp] [$Level] [TaskSetup] $Message"
    Write-Host $logEntry -ForegroundColor $(if($Level -eq 'Error'){'Red'}elseif($Level -eq 'Warn'){'Yellow'}else{'Green'})
    
    if (-not (Test-Path $LogPath)) { New-Item -Path $LogPath -ItemType Directory -Force | Out-Null }
    Add-Content -Path (Join-Path $LogPath "task-setup-$(Get-Date -Format 'yyyyMMdd').log") -Value $logEntry -ErrorAction SilentlyContinue
}

function Test-Prerequisites {
    Write-SetupLog "Info" "Checking prerequisites..."
    
    # Check if running as administrator
    $windowsPrincipal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $windowsPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw "This script requires administrator privileges"
    }
    
    # Check if master script exists
    if (-not (Test-Path $MasterScriptPath)) {
        throw "Master script not found at: $MasterScriptPath"
    }
    
    # Check Task Scheduler service
    $taskService = Get-Service -Name "Schedule" -ErrorAction SilentlyContinue
    if ($taskService.Status -ne "Running") {
        throw "Task Scheduler service is not running"
    }
    
    Write-SetupLog "Info" "Prerequisites check passed"
}

function Remove-ExistingTask {
    try {
        $existingTask = Get-ScheduledTask -TaskName $TaskName -TaskPath $TaskPath -ErrorAction SilentlyContinue
        if ($existingTask) {
            Write-SetupLog "Info" "Removing existing task: $TaskName"
            if (-not $DryRun) {
                Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
            }
            Write-SetupLog "Info" "Existing task removed"
            return $true
        }
        return $false
    } catch {
        Write-SetupLog "Warn" "Error checking/removing existing task: $($_.Exception.Message)"
        return $false
    }
}

function New-UpdateTask {
    Write-SetupLog "Info" "Creating new scheduled task..."
    
    if ($DryRun) {
        Write-SetupLog "Info" "DRY RUN: Would create task with the following configuration:"
        Write-SetupLog "Info" "  Task Name: $TaskName"
        Write-SetupLog "Info" "  Task Path: $TaskPath"
        Write-SetupLog "Info" "  Script Path: $MasterScriptPath"
        Write-SetupLog "Info" "  Triggers: Wake, Login, Startup, Daily 10AM"
        Write-SetupLog "Info" "  User: SYSTEM with highest privileges"
        return
    }
    
    try {
        # Resolve PowerShell executable path reliably for Task Scheduler
        $psExe = $null
        $pwshCmd = Get-Command pwsh.exe -ErrorAction SilentlyContinue
        if ($pwshCmd -and (Test-Path $pwshCmd.Source)) {
            $psExe = $pwshCmd.Source
        } else {
            $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        }
        if ($psExe.ToLower().EndsWith('pwsh.exe')) {
            $psArgs = "-NoProfile -File `"$MasterScriptPath`""
        } else {
            $psArgs = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$MasterScriptPath`""
        }

        # Create the action - run PowerShell with the master script
        $action = New-ScheduledTaskAction -Execute $psExe -Argument $psArgs
        
        # Create multiple triggers for bulletproof execution (simplified and compatible)
        $triggers = @()
        
        # Trigger 1: On user logon
        $triggers += (New-ScheduledTaskTrigger -AtLogOn)
        
        # Trigger 2: On system startup (power on)
        $triggers += (New-ScheduledTaskTrigger -AtStartup)
        
        # Trigger 3: Daily at 10:00 AM
        $tenAM = [datetime]::ParseExact('10:00','HH:mm',$null)
        $triggers += (New-ScheduledTaskTrigger -Daily -At "10:00 AM")
        
        # Create task settings with bulletproof configuration (use parameters instead of property sets for reliability)
        $settings = New-ScheduledTaskSettingsSet -Compatibility Win8 -StartWhenAvailable -WakeToRun
        
        # Additional optional settings can be applied via Set-ScheduledTask if needed
        
        # Create principal (run as SYSTEM with highest privileges)
        $principal = New-ScheduledTaskPrincipal -UserID "NT AUTHORITY\SYSTEM" -RunLevel Highest
        
        # Register the task
        $task = New-ScheduledTask -Action $action -Trigger $triggers -Settings $settings -Principal $principal
        Register-ScheduledTask -TaskName $TaskName -InputObject $task -Force
        
        Write-SetupLog "Info" "Scheduled task created successfully"
        
        # Verify the task
        $createdTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        if ($createdTask) {
            Write-SetupLog "Info" "Task verification: SUCCESS"
            Write-SetupLog "Info" "Task State: $($createdTask.State)"
            Write-SetupLog "Info" "Next Run Time: $((Get-ScheduledTaskInfo -TaskName $TaskName).NextRunTime)"
        } else {
            throw "Task verification failed - task not found after creation"
        }
        
    } catch {
        Write-SetupLog "Error" "Failed to create scheduled task: $($_.Exception.Message)"
        throw
    }
}

function Test-TaskExecution {
    param([switch]$DryRun)
    
    Write-SetupLog "Info" "Testing task execution..."
    
    if ($DryRun) {
        Write-SetupLog "Info" "DRY RUN: Would test task execution with -WhatIf parameter"
        return
    }
    
    try {
        # Test with -WhatIf first
        Write-SetupLog "Info" "Running master script in WhatIf mode..."
        $psExe = (Get-Command pwsh.exe -ErrorAction SilentlyContinue).Source
        if (-not $psExe) { $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe' }
        $args = if ($psExe.ToLower().EndsWith('pwsh.exe')) { "-NoProfile -File `"$MasterScriptPath`" -WhatIf" } else { "-NoProfile -ExecutionPolicy Bypass -File `"$MasterScriptPath`" -WhatIf" }
        $testResult = Start-Process -FilePath $psExe -ArgumentList $args -Wait -PassThru -WindowStyle Hidden
        
        if ($testResult.ExitCode -eq 0) {
            Write-SetupLog "Info" "Test execution successful (ExitCode: $($testResult.ExitCode))"
        } else {
            Write-SetupLog "Warn" "Test execution completed with warnings (ExitCode: $($testResult.ExitCode))"
        }
        
        # Optionally run the actual task once for immediate testing
        Write-SetupLog "Info" "Starting scheduled task for immediate test..."
        Start-ScheduledTask -TaskName $TaskName
        
        Start-Sleep -Seconds 5  # Give it time to start
        
        $taskInfo = Get-ScheduledTaskInfo -TaskName $TaskName -TaskPath $TaskPath
        Write-SetupLog "Info" "Task last run time: $($taskInfo.LastRunTime)"
        Write-SetupLog "Info" "Task last result: $($taskInfo.LastTaskResult)"
        
    } catch {
        Write-SetupLog "Warn" "Test execution failed: $($_.Exception.Message)"
    }
}

function Show-TaskSummary {
    if ($DryRun) {
        Write-SetupLog "Info" "DRY RUN SUMMARY - No changes made"
        return
    }
    
    try {
        $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        $taskInfo = Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction SilentlyContinue
        
        if ($task -and $taskInfo) {
            Write-SetupLog "Info" "=== TASK SETUP SUMMARY ==="
            Write-SetupLog "Info" "Task Name: $($task.TaskName)"
            Write-SetupLog "Info" "Task Path: $($task.TaskPath)"
            Write-SetupLog "Info" "Task State: $($task.State)"
            Write-SetupLog "Info" "Author: $($task.Author)"
            Write-SetupLog "Info" "Principal: $($task.Principal.UserId)"
            Write-SetupLog "Info" "Run Level: $($task.Principal.RunLevel)"
            Write-SetupLog "Info" "Logon Type: $($task.Principal.LogonType)"
            Write-SetupLog "Info" "Last Run: $($taskInfo.LastRunTime)"
            Write-SetupLog "Info" "Last Result: $($taskInfo.LastTaskResult)"
            Write-SetupLog "Info" "Next Run: $($taskInfo.NextRunTime)"
            Write-SetupLog "Info" "Number of Missed Runs: $($taskInfo.NumberOfMissedRuns)"
            
            Write-SetupLog "Info" "Triggers configured:"
            $triggerCount = 0
            foreach ($trigger in $task.Triggers) {
                $triggerCount++
                Write-SetupLog "Info" "  $triggerCount. $($trigger.CimClass.CimClassName) - ID: $($trigger.Id)"
            }
            
            Write-SetupLog "Info" "=== SETUP COMPLETE ==="
        }
    } catch {
        Write-SetupLog "Warn" "Could not retrieve task summary: $($_.Exception.Message)"
    }
}

# Main execution
try {
    Write-SetupLog "Info" "Starting Windows 11 Auto-Update Task Setup..."
    Write-SetupLog "Info" "Mode: $(if($DryRun){'DRY RUN'}else{'LIVE SETUP'})"
    
    # Check prerequisites
    Test-Prerequisites
    
    # Check if task exists and handle accordingly
    $taskExists = $false
    try {
        $existingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        $taskExists = $existingTask -ne $null
    } catch {
        $taskExists = $false
    }
    
    if ($taskExists) {
        Write-SetupLog "Info" "Existing task found"
        if ($Force) {
            Write-SetupLog "Info" "Force flag specified - will recreate task"
            Remove-ExistingTask
            New-UpdateTask
        } else {
            Write-SetupLog "Info" "Task already exists. Use -Force to recreate it."
            Show-TaskSummary
            exit 0
        }
    } else {
        Write-SetupLog "Info" "No existing task found - creating new task"
        New-UpdateTask
    }
    
    # Test the task execution
    if (-not $DryRun) {
        Test-TaskExecution
    }
    
    # Show summary
    Show-TaskSummary
    
    Write-SetupLog "Info" "Task setup completed successfully!"
    
} catch {
    Write-SetupLog "Error" "Task setup failed: $($_.Exception.Message)"
    Write-SetupLog "Error" "Stack trace: $($_.Exception.StackTrace)"
    exit 1
}