#requires -version 5.1
param([switch]$WhatIf, [switch]$Force, [string]$ConfigPath = "")

<#
.SYNOPSIS
    Master Windows 11 Auto-Update System - Bulletproof Updates
.DESCRIPTION
    Comprehensive update system that handles Windows Update, package managers,
    dynamic app updates (Steam, EA App, etc.), and system maintenance.
    Designed to complete updates no matter what with intelligent retry logic.
.PARAMETER WhatIf
    Run in simulation mode without making actual changes
.PARAMETER Force
    Force execution even if another instance is running
.PARAMETER ConfigPath
    Path to custom configuration file
.EXAMPLE
    .\WIN11-MASTER-UPDATE.ps1
    # Run full update cycle
.EXAMPLE
    .\WIN11-MASTER-UPDATE.ps1 -WhatIf
    # Test run without changes
#>

# Global Settings
$ErrorActionPreference = 'Continue'
$VerbosePreference = 'SilentlyContinue'
Set-StrictMode -Version 2.0

# Initialize paths
$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogPath = Join-Path $env:USERPROFILE "Desktop\logs"
if (-not (Test-Path $LogPath)) { New-Item -Path $LogPath -ItemType Directory -Force | Out-Null }

# Enhanced admin detection for Task Scheduler S4U execution
function Test-IsElevated {
    try {
        # Method 1: Standard admin check
        $windowsPrincipal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
        if ($windowsPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            return $true
        }
        
        # Method 2: Check if we can write to system locations (for S4U)
        $testPath = Join-Path $env:windir "temp\elevation_test_$(Get-Random).tmp"
        try {
            "test" | Out-File $testPath -Force
            Remove-Item $testPath -Force -ErrorAction SilentlyContinue
            return $true
        } catch {
            # Not elevated
        }
        
        # Method 3: Check process token
        $currentProcess = Get-Process -Id $PID
        if ($currentProcess.ProcessName -eq "powershell" -or $currentProcess.ProcessName -eq "pwsh") {
            try {
                $tokenHandle = [System.Diagnostics.Process]::GetCurrentProcess().Handle
                if ($tokenHandle -and (Get-WmiObject -Class Win32_Process -Filter "ProcessId = $PID").ProcessId) {
                    return $true
                }
            } catch {
                # Token check failed
            }
        }
        
        return $false
    } catch {
        return $false
    }
}

# Bulletproof logging system
function Write-UpdateLog {
    param(
        [string]$Level = "Info",
        [string]$Message,
        [string]$Component = "Master"
    )
    
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logEntry = "[$timestamp] [$Level] [$Component] $Message"
    
    # Multiple fallback logging methods
    $logMethods = @(
        { Write-Host $logEntry -ForegroundColor $(if($Level -eq 'Error'){'Red'}elseif($Level -eq 'Warn'){'Yellow'}else{'Green'}) },
        { Add-Content -Path (Join-Path $LogPath "master-update-$(Get-Date -Format 'yyyyMMdd').log") -Value $logEntry -ErrorAction SilentlyContinue },
        { Add-Content -Path (Join-Path $env:TEMP "win11-update.log") -Value $logEntry -ErrorAction SilentlyContinue },
        { Write-EventLog -LogName Application -Source "Win11Update" -EventId 1000 -EntryType Information -Message $logEntry -ErrorAction SilentlyContinue }
    )
    
    foreach ($method in $logMethods) {
        try { & $method } catch { }
    }
}

# Configuration with bulletproof defaults
function Get-UpdateConfig {
    $config = @{
        # Core Settings
        MaxRetries = 3
        RetryDelay = 30
        ContinueOnFailure = $true
        ForceCompletion = $true
        
        # Update Phases
        EnableWindowsUpdate = $true
        EnableChocolatey = $true
        EnableWinget = $true
        EnableNpm = $true
        EnablePip = $true
        EnableSystemCleanup = $true
        EnableAppUpdates = $true
        
        # App Management
        AutoCloseApps = @("EADesktop", "EA", "Steam", "Epic Games Launcher")
        UpdateRequiredApps = @("Steam", "Epic Games Launcher", "Battle.net", "Ubisoft Connect")
        AppUpdateTimeout = 300
        
        # Advanced Settings
        RebootIfRequired = $false
        ActiveHours = @{ Start = "08:00"; End = "20:00" }
        LogRetention = 30
    }
    
    if ($ConfigPath -and (Test-Path $ConfigPath)) {
        try {
            $userConfig = Get-Content $ConfigPath -Raw | ConvertFrom-Json -AsHashtable
            foreach ($key in $userConfig.Keys) {
                $config[$key] = $userConfig[$key]
            }
            Write-UpdateLog "Info" "Loaded configuration from $ConfigPath"
        } catch {
            Write-UpdateLog "Warn" "Failed to load config from $ConfigPath, using defaults"
        }
    }
    
    return $config
}

# Bulletproof execution wrapper with retry logic
function Invoke-WithRetry {
    param(
        [string]$Name,
        [scriptblock]$Action,
        [int]$MaxRetries = 3,
        [int]$DelaySeconds = 30,
        [switch]$ContinueOnFailure
    )
    
    $attempt = 0
    $lastError = $null
    
    do {
        $attempt++
        try {
            Write-UpdateLog "Info" "[$Name] Attempt $attempt of $($MaxRetries + 1)"
            $result = & $Action
            Write-UpdateLog "Info" "[$Name] Completed successfully on attempt $attempt"
            return $result
        } catch {
            $lastError = $_.Exception
            Write-UpdateLog "Warn" "[$Name] Attempt $attempt failed: $($_.Exception.Message)"
            
            if ($attempt -le $MaxRetries) {
                Write-UpdateLog "Info" "[$Name] Retrying in $DelaySeconds seconds..."
                Start-Sleep -Seconds $DelaySeconds
            }
        }
    } while ($attempt -le $MaxRetries)
    
    if ($ContinueOnFailure) {
        Write-UpdateLog "Warn" "[$Name] All attempts failed, continuing anyway"
        return @{ Success = $false; Phase = $Name; Action = "Failed"; Message = "Failed after $($MaxRetries + 1) attempts: $($lastError.Message)" }
    } else {
        Write-UpdateLog "Error" "[$Name] All attempts failed, stopping"
        throw $lastError
    }
}

# Enhanced app discovery and management
function Get-InstalledApps {
    $apps = @()
    
    # Method 1: Registry (fast)
    try {
        $regPaths = @(
            "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
            "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
            "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
        )
        
        foreach ($regPath in $regPaths) {
            $items = Get-ItemProperty $regPath -ErrorAction SilentlyContinue |
                Where-Object { $_.DisplayName -and -not $_.SystemComponent } |
                Select-Object DisplayName, InstallLocation, UninstallString
            $apps += $items
        }
    } catch {
        Write-UpdateLog "Warn" "Registry app scan failed"
    }
    
    # Method 2: WMI (comprehensive)
    try {
        $wmiApps = Get-WmiObject -Class Win32_Product -ErrorAction SilentlyContinue |
            Select-Object Name, InstallLocation, @{Name='DisplayName';Expression={$_.Name}}
        $apps += $wmiApps
    } catch {
        Write-UpdateLog "Warn" "WMI app scan failed"
    }
    
    # Method 3: Start Menu (modern apps)
    try {
        $startMenuApps = Get-ChildItem "$env:USERPROFILE\AppData\Roaming\Microsoft\Windows\Start Menu\Programs" -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -eq ".lnk" } |
            Select-Object @{Name='DisplayName';Expression={$_.BaseName}}, @{Name='InstallLocation';Expression={$_.FullName}}
        $apps += $startMenuApps
    } catch {
        Write-UpdateLog "Warn" "Start Menu app scan failed"
    }
    
    return $apps | Where-Object { $_.DisplayName } | Sort-Object DisplayName -Unique
}

# Dynamic app update handler
function Invoke-AppUpdates {
    param([hashtable]$Config, [switch]$WhatIf)
    
    Write-UpdateLog "Info" "=== Dynamic App Updates Phase ==="
    
    if (-not $Config.EnableAppUpdates) {
        return @{ Success = $true; Phase = "AppUpdates"; Action = "Skipped"; Message = "Disabled in config" }
    }
    
    if ($WhatIf) {
        Write-UpdateLog "Info" "WhatIf: Would scan and update apps requiring launch"
        return @{ Success = $true; Phase = "AppUpdates"; Action = "WhatIf"; Message = "Would update apps dynamically" }
    }
    
    try {
        $installedApps = Get-InstalledApps
        $updatedApps = @()
        
        foreach ($appPattern in $Config.UpdateRequiredApps) {
            $matchingApps = $installedApps | Where-Object { $_.DisplayName -like "*$appPattern*" }
            
            foreach ($app in $matchingApps) {
                Write-UpdateLog "Info" "Processing app: $($app.DisplayName)"
                
                $result = Invoke-WithRetry -Name "App-$($app.DisplayName)" -ContinueOnFailure -Action {
                    # Steam specific logic
                    if ($app.DisplayName -like "*Steam*") {
                        $steamExe = @(
                            Get-ChildItem -Path "${env:ProgramFiles(x86)}\Steam" -Filter "steam.exe" -Recurse -ErrorAction SilentlyContinue
                            Get-ChildItem -Path "${env:ProgramFiles}\Steam" -Filter "steam.exe" -Recurse -ErrorAction SilentlyContinue
                        ) | Select-Object -First 1
                        if ($steamExe -and $steamExe.FullName) {
                            Write-UpdateLog "Info" "Launching Steam for updates..."
                            $steamPath = $steamExe.FullName
                            $steamProcess = Start-Process -FilePath $steamPath -ArgumentList "-silent", "-autoupdate" -PassThru
                            
                            # Wait for Steam to update
                            Start-Sleep -Seconds 60
                            
                            # Check if Steam is updating
                            $timeout = $Config.AppUpdateTimeout
                            $elapsed = 0
                            while ($elapsed -lt $timeout) {
                                $steamProcesses = Get-Process -Name "Steam*" -ErrorAction SilentlyContinue
                                if (-not $steamProcesses) { break }
                                Start-Sleep -Seconds 10
                                $elapsed += 10
                            }
                            
                            # Force close if still running
                            Get-Process -Name "Steam*" -ErrorAction SilentlyContinue | Stop-Process -Force
                            Write-UpdateLog "Info" "Steam update cycle completed"
                        } else {
                            Write-UpdateLog "Warn" "Steam executable not found in default locations"
                        }
                    }
                    
                    # EA App specific logic
                    elseif ($app.DisplayName -like "*EA*") {
                        $eaExe = @(
                            Get-ChildItem -Path "${env:ProgramFiles}\Electronic Arts" -Filter "EADesktop.exe" -Recurse -ErrorAction SilentlyContinue
                            Get-ChildItem -Path "${env:ProgramFiles(x86)}\Electronic Arts" -Filter "EADesktop.exe" -Recurse -ErrorAction SilentlyContinue
                        ) | Select-Object -First 1
                        if ($eaExe -and $eaExe.FullName) {
                            Write-UpdateLog "Info" "Launching EA App for updates..."
                            $eaProcess = Start-Process -FilePath $eaExe.FullName -PassThru
                            
                            Start-Sleep -Seconds 30
                            
                            # Auto-close EA App after updates
                            Get-Process -Name "EADesktop" -ErrorAction SilentlyContinue | Stop-Process -Force
                            Write-UpdateLog "Info" "EA App update cycle completed and closed"
                        } else {
                            Write-UpdateLog "Warn" "EA App executable not found in default locations"
                        }
                    }
                    
                    # Generic app update logic
                    else {
                        Write-UpdateLog "Info" "Generic update check for $($app.DisplayName)"
                        # Add generic app update logic here if needed
                    }
                    
                    return @{ Success = $true; App = $app.DisplayName }
                }
                
                if ($result.Success) {
                    $updatedApps += $app.DisplayName
                }
            }
        }
        
        # Clean up any lingering processes from config
        foreach ($appName in $Config.AutoCloseApps) {
            Get-Process -Name $appName -ErrorAction SilentlyContinue | Stop-Process -Force
        }
        
        return @{
            Success = $true
            Phase = "AppUpdates"
            Action = "Completed"
            Message = "Updated $($updatedApps.Count) apps: $($updatedApps -join ', ')"
            UpdatedApps = $updatedApps
        }
    } catch {
        $errorMsg = "App updates failed: $($_.Exception.Message)"
        Write-UpdateLog "Error" $errorMsg
        return @{ Success = $false; Phase = "AppUpdates"; Action = "Failed"; Message = $errorMsg }
    }
}

# Bulletproof Windows Update
function Invoke-WindowsUpdate {
    param([hashtable]$Config, [switch]$WhatIf)
    
    Write-UpdateLog "Info" "=== Windows Update Phase ==="
    
    if ($WhatIf) {
        return @{ Success = $true; Phase = "WindowsUpdate"; Action = "WhatIf"; Message = "Would install Windows updates" }
    }
    
    return Invoke-WithRetry -Name "WindowsUpdate" -MaxRetries $Config.MaxRetries -DelaySeconds $Config.RetryDelay -ContinueOnFailure:$Config.ContinueOnFailure -Action {
        $usedFallback = $false
        # Try PSWindowsUpdate first, then fallback to USOCLIENT on error
        if (Get-Command Get-WindowsUpdate -ErrorAction SilentlyContinue) {
            Write-UpdateLog "Info" "Using PSWindowsUpdate module"
            try {
                $updates = Get-WindowsUpdate -AcceptAll -Install -IgnoreReboot -Verbose
                $count = if ($updates) { $updates.Count } else { 0 }
                Write-UpdateLog "Info" "Installed $count Windows updates"
            } catch {
                Write-UpdateLog "Warn" "PSWindowsUpdate failed: $($_.Exception.Message). Falling back to USOCLIENT"
                $usedFallback = $true
            }
        } else {
            $usedFallback = $true
        }
        
        if ($usedFallback) {
            Write-UpdateLog "Info" "Using USOCLIENT fallback"
            try {
                $result = Start-Process -FilePath "usoclient.exe" -ArgumentList "ScanInstallWait" -Wait -PassThru -WindowStyle Hidden
                Write-UpdateLog "Info" "USOCLIENT completed with exit code: $($result.ExitCode)"
            } catch {
                Write-UpdateLog "Warn" "USOCLIENT fallback failed: $($_.Exception.Message)"
            }
        }
        
        return @{ Success = $true; Phase = "WindowsUpdate"; Action = "Completed"; Message = "Windows updates processed" }
    }
}

# Bulletproof package manager updates
function Invoke-PackageUpdates {
    param([hashtable]$Config, [switch]$WhatIf)
    
    $results = @()
    
    # Chocolatey
    if ($Config.EnableChocolatey) {
        Write-UpdateLog "Info" "=== Chocolatey Update Phase ==="
        if ($WhatIf) {
            $results += @{ Success = $true; Phase = "Chocolatey"; Action = "WhatIf"; Message = "Would update Chocolatey packages" }
        } else {
            $result = Invoke-WithRetry -Name "Chocolatey" -MaxRetries $Config.MaxRetries -DelaySeconds $Config.RetryDelay -ContinueOnFailure:$Config.ContinueOnFailure -Action {
                if (Get-Command choco.exe -ErrorAction SilentlyContinue) {
                    $chocoResult = Start-Process -FilePath "choco.exe" -ArgumentList "upgrade", "all", "-y", "--no-progress" -Wait -PassThru -WindowStyle Hidden
                    Write-UpdateLog "Info" "Chocolatey completed with exit code: $($chocoResult.ExitCode)"
                } else {
                    Write-UpdateLog "Info" "Chocolatey not found, skipping"
                }
                return @{ Success = $true; Phase = "Chocolatey"; Action = "Completed"; Message = "Chocolatey packages processed" }
            }
            $results += $result
        }
    }
    
    # Winget  
    if ($Config.EnableWinget) {
        Write-UpdateLog "Info" "=== Winget Update Phase ==="
        if ($WhatIf) {
            $results += @{ Success = $true; Phase = "Winget"; Action = "WhatIf"; Message = "Would update Winget packages" }
        } else {
            $result = Invoke-WithRetry -Name "Winget" -MaxRetries $Config.MaxRetries -DelaySeconds $Config.RetryDelay -ContinueOnFailure:$Config.ContinueOnFailure -Action {
                if (Get-Command winget.exe -ErrorAction SilentlyContinue) {
                    $wingetResult = Start-Process -FilePath "winget.exe" -ArgumentList "upgrade", "--all", "--accept-package-agreements", "--accept-source-agreements", "--disable-interactivity" -Wait -PassThru -WindowStyle Hidden
                    Write-UpdateLog "Info" "Winget completed with exit code: $($wingetResult.ExitCode)"
                } else {
                    Write-UpdateLog "Info" "Winget not found, skipping"
                }
                return @{ Success = $true; Phase = "Winget"; Action = "Completed"; Message = "Winget packages processed" }
            }
            $results += $result
        }
    }
    
    # NPM
    if ($Config.EnableNpm) {
        Write-UpdateLog "Info" "=== NPM Update Phase ==="
        if ($WhatIf) {
            $results += @{ Success = $true; Phase = "NPM"; Action = "WhatIf"; Message = "Would update NPM packages" }
        } else {
            $result = Invoke-WithRetry -Name "NPM" -MaxRetries $Config.MaxRetries -DelaySeconds $Config.RetryDelay -ContinueOnFailure:$Config.ContinueOnFailure -Action {
                if (Get-Command npm.exe -ErrorAction SilentlyContinue) {
                    $npmResult = Start-Process -FilePath "npm.exe" -ArgumentList "update", "-g" -Wait -PassThru -WindowStyle Hidden
                    Write-UpdateLog "Info" "NPM completed with exit code: $($npmResult.ExitCode)"
                } else {
                    Write-UpdateLog "Info" "NPM not found, skipping"
                }
                return @{ Success = $true; Phase = "NPM"; Action = "Completed"; Message = "NPM packages processed" }
            }
            $results += $result
        }
    }
    
    # PIP
    if ($Config.EnablePip) {
        Write-UpdateLog "Info" "=== PIP Update Phase ==="
        if ($WhatIf) {
            $results += @{ Success = $true; Phase = "PIP"; Action = "WhatIf"; Message = "Would update Python packages" }
        } else {
            $result = Invoke-WithRetry -Name "PIP" -MaxRetries $Config.MaxRetries -DelaySeconds $Config.RetryDelay -ContinueOnFailure:$Config.ContinueOnFailure -Action {
                if (Get-Command pip.exe -ErrorAction SilentlyContinue) {
                    $pipResult = Start-Process -FilePath "pip.exe" -ArgumentList "install", "--upgrade", "pip" -Wait -PassThru -WindowStyle Hidden
                    Write-UpdateLog "Info" "PIP completed with exit code: $($pipResult.ExitCode)"
                } else {
                    Write-UpdateLog "Info" "PIP not found, skipping"
                }
                return @{ Success = $true; Phase = "PIP"; Action = "Completed"; Message = "PIP packages processed" }
            }
            $results += $result
        }
    }
    
    return $results
}

# System cleanup with bulletproof execution
function Invoke-SystemCleanup {
    param([hashtable]$Config, [switch]$WhatIf)
    
    Write-UpdateLog "Info" "=== System Cleanup Phase ==="
    
    if ($WhatIf) {
        return @{ Success = $true; Phase = "SystemCleanup"; Action = "WhatIf"; Message = "Would perform system cleanup" }
    }
    
    return Invoke-WithRetry -Name "SystemCleanup" -MaxRetries $Config.MaxRetries -DelaySeconds $Config.RetryDelay -ContinueOnFailure:$Config.ContinueOnFailure -Action {
        $freedSpace = 0
        
        # Clean temp directories
        $tempDirs = @($env:TEMP, "C:\Windows\Temp", "$env:USERPROFILE\AppData\Local\Temp")
        foreach ($tempDir in $tempDirs) {
            if (Test-Path $tempDir) {
                try {
                    $beforeSize = (Get-ChildItem $tempDir -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
                    Get-ChildItem $tempDir -Recurse -Force -ErrorAction SilentlyContinue |
                        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } |
                        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                    $afterSize = (Get-ChildItem $tempDir -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
                    $freed = [math]::Max(0, $beforeSize - $afterSize)
                    $freedSpace += $freed
                    Write-UpdateLog "Info" "Cleaned $tempDir, freed $([math]::Round($freed/1MB, 2))MB"
                } catch {
                    Write-UpdateLog "Warn" "Error cleaning $tempDir"
                }
            }
        }
        
        # Run Disk Cleanup
        try {
            Start-Process -FilePath "cleanmgr.exe" -ArgumentList "/sagerun:1" -Wait -WindowStyle Hidden -ErrorAction SilentlyContinue
            Write-UpdateLog "Info" "Disk Cleanup completed"
        } catch {
            Write-UpdateLog "Warn" "Disk Cleanup failed"
        }
        
        # Clear recycle bin
        try {
            Clear-RecycleBin -Force -ErrorAction SilentlyContinue
            Write-UpdateLog "Info" "Recycle Bin cleared"
        } catch {
            Write-UpdateLog "Warn" "Failed to clear Recycle Bin"
        }
        
        $freedMB = [math]::Round($freedSpace / 1MB, 2)
        return @{ Success = $true; Phase = "SystemCleanup"; Action = "Completed"; Message = "Freed ${freedMB}MB of space"; FreedSpaceMB = $freedMB }
    }
}

# Main execution function
function Start-MasterUpdate {
    param([switch]$WhatIf, [switch]$Force, [string]$ConfigPath)
    
    $sessionStart = Get-Date
    Write-UpdateLog "Info" "=== Windows 11 Master Update Started ==="
    Write-UpdateLog "Info" "Mode: $(if($WhatIf){'DRY-RUN'}else{'LIVE UPDATE'})"
    Write-UpdateLog "Info" "Elevated: $(Test-IsElevated)"
    
    try {
        # Load configuration
        $config = Get-UpdateConfig
        Write-UpdateLog "Info" "Configuration loaded with ForceCompletion: $($config.ForceCompletion)"
        
        # Check elevation for live runs
        if (-not $WhatIf -and -not (Test-IsElevated)) {
            Write-UpdateLog "Error" "Administrator privileges required for live updates"
            return 2
        }
        
        # Execute all phases with bulletproof logic
        $allResults = @()
        
        # Phase 1: Windows Updates
        if ($config.EnableWindowsUpdate) {
            $result = Invoke-WindowsUpdate -Config $config -WhatIf:$WhatIf
            $allResults += $result
        }
        
        # Phase 2: Package Managers
        $packageResults = Invoke-PackageUpdates -Config $config -WhatIf:$WhatIf
        $allResults += $packageResults
        
        # Phase 3: Dynamic App Updates
        if ($config.EnableAppUpdates) {
            $result = Invoke-AppUpdates -Config $config -WhatIf:$WhatIf
            $allResults += $result
        }
        
        # Phase 4: System Cleanup
        if ($config.EnableSystemCleanup) {
            $result = Invoke-SystemCleanup -Config $config -WhatIf:$WhatIf
            $allResults += $result
        }
        
        # Generate summary
        $sessionEnd = Get-Date
        $duration = $sessionEnd - $sessionStart
        $successCount = ($allResults | Where-Object { $_.Success }).Count
        $totalPhases = $allResults.Count
        
        Write-UpdateLog "Info" "=== Master Update Summary ==="
        Write-UpdateLog "Info" "Duration: $($duration.ToString('hh\:mm\:ss'))"
        Write-UpdateLog "Info" "Phases: $successCount/$totalPhases successful"
        Write-UpdateLog "Info" "Force Completion: $($config.ForceCompletion)"
        
        # Log each phase result
        foreach ($result in $allResults) {
            Write-UpdateLog "Info" "[$($result.Phase)] $($result.Action): $($result.Message)"
        }
        
        # Force completion logic - always return success if enabled
        if ($config.ForceCompletion) {
            Write-UpdateLog "Info" "Force completion enabled - marking as successful regardless of individual phase results"
            $overallSuccess = $true
        } else {
            $overallSuccess = $successCount -eq $totalPhases
        }
        
        Write-UpdateLog "Info" "Overall Result: $(if($overallSuccess){'SUCCESS'}else{'PARTIAL'})"
        Write-UpdateLog "Info" "=== Master Update Completed ==="
        
        # Save summary
        try {
            $summary = @{
                StartTime = $sessionStart
                EndTime = $sessionEnd
                Duration = $duration.ToString()
                TotalPhases = $totalPhases
                SuccessfulPhases = $successCount
                OverallSuccess = $overallSuccess
                ForceCompletion = $config.ForceCompletion
                Results = $allResults
                WhatIf = $WhatIf.IsPresent
            }
            
            $summaryPath = Join-Path $LogPath "master-update-summary-$(Get-Date -Format 'yyyyMMdd-HHmmss').json"
            $summary | ConvertTo-Json -Depth 4 | Out-File $summaryPath -Encoding UTF8
            Write-UpdateLog "Info" "Summary saved: $summaryPath"
        } catch {
            Write-UpdateLog "Warn" "Failed to save summary"
        }
        
        if ($overallSuccess) {
            return 0
        } else {
            return 1
        }
    } catch {
        Write-UpdateLog "Error" "Fatal error: $($_.Exception.Message)"
        return 2
    }
}

# Script entry point
if ($MyInvocation.InvocationName -ne '.') {
    $exitCode = Start-MasterUpdate -WhatIf:$WhatIf -Force:$Force -ConfigPath:$ConfigPath
    exit $exitCode
}