# Windows 11 Auto-Maintenance System

A comprehensive, hands-off Windows 11 maintenance solution that automatically updates your system, manages software packages, and performs system cleanup with intelligent scheduling and reboot management.

## 🎯 Overview

This system provides **Windows 11 equivalents** of macOS auto-update and dynamic app launcher scripts, specifically designed for:
- **Daily automated updates at 10:00 AM**
- **Updates on login/unlock** (when you wake up or login)
- **Completely hands-off operation** for admin updates
- **Smart reboot scheduling** outside active hours
- **Comprehensive logging** and error handling

### Key Features

- 🔄 **Windows Update** - Automatic system updates via PSWindowsUpdate
- 📦 **Package Managers** - Chocolatey, Winget, npm, pip updates
- 🏪 **Microsoft Store** - Automatic app updates
- 🧹 **System Cleanup** - DISM, temp files, recycle bin, cache cleaning
- 🔒 **UAC-Free Execution** - Scheduled tasks run elevated automatically
- ⏰ **Smart Scheduling** - Respects active hours, handles reboots intelligently
- 📊 **Rich Logging** - Detailed logs with JSON summaries
- 🔔 **Toast Notifications** - Status updates via Windows notifications

## 📋 Prerequisites

- **Windows 11** (optimized for, may work on Windows 10)
- **PowerShell 5.1+** (Windows PowerShell or PowerShell 7)
- **Administrator privileges** (for initial setup only)
- **Internet connection** for updates

### Optional Tools (Auto-installed)
- Chocolatey package manager
- PSWindowsUpdate module
- BurntToast module for notifications

## 🚀 Quick Start

### 1. One-Time Setup

1. **Open PowerShell as Administrator**
2. **Navigate to the repository**:
   ```powershell
   cd "C:\Users\$env:USERNAME\Desktop\win11-auto-maintenance"
   ```
3. **Run the setup script**:
   ```powershell
   .\scripts\setup.ps1
   ```

This will:
- Install required modules (PSWindowsUpdate, BurntToast)
- Configure Chocolatey if missing
- Create scheduled tasks for daily and login/unlock triggers
- Set up logging directories
- Perform validation

### 2. Manual Trigger (Optional)

To run updates immediately without waiting for scheduled times:

```powershell
.\scripts\Run-AutoUpdate-Elevated.ps1
```

### 3. Check Logs

View update results in:
- `%USERPROFILE%\Desktop\logs\` (primary location)
- `C:\ProgramData\Win11AutoMaintenance\logs\` (fallback)

## 📁 Repository Structure

```
win11-auto-maintenance/
├── scripts/
│   ├── WIN11-AUTO-UPDATE.ps1           # Main update script
│   ├── WIN11-APP-LAUNCHER.ps1          # App launcher (future)
│   ├── setup.ps1                       # One-time setup script
│   ├── uninstall.ps1                   # Cleanup script
│   ├── Run-AutoUpdate-Elevated.ps1     # Manual trigger (UAC-free)
│   └── lib/
│       ├── Common.psm1                 # Shared utilities
│       ├── WindowsUpdate.psm1          # Windows Update integration
│       ├── AppDiscovery.psm1           # App discovery (future)
│       └── ProcessTools.psm1           # Process management (future)
├── scheduler/
│   ├── templates/                      # Task Scheduler XML templates
│   └── generated/                      # Generated task definitions
├── config/
│   ├── auto-update.config.json         # Main configuration
│   ├── launcher.config.json            # App launcher config (future)
│   └── exclusions-default.json         # Default app exclusions
└── logs/                              # Local logs directory
```

## ⚙️ Configuration

### Main Configuration (`config/auto-update.config.json`)

```json
{
  "EnableMicrosoftUpdate": true,
  "AllowReboot": false,
  "RebootOutsideActiveHours": true,
  "ActiveHoursStart": "08:00",
  "ActiveHoursEnd": "20:00",
  "EnableChocolatey": true,
  "EnableWinget": true,
  "EnableStoreUpdates": true,
  "EnableNpm": true,
  "EnablePip": true,
  "EnableCleanup": true,
  "NotificationToasts": true,
  "LogRetentionDays": 14,
  "LockName": "Global.Win11AutoUpdate"
}
```

### Key Settings

- **`AllowReboot`**: Set to `true` for automatic reboots when updates require them
- **`RebootOutsideActiveHours`**: Schedules reboots outside your active hours
- **`ActiveHours*`**: Define when you typically use your computer
- **Enable/Disable** specific update phases as needed

## 🕐 Scheduling

The system creates two scheduled tasks:

### 1. Daily Updates
- **Name**: "Win11 Auto Update Daily"
- **Trigger**: Every day at 10:00 AM
- **Conditions**: Network available, run whether user is logged on or not

### 2. Login/Unlock Updates  
- **Name**: "Win11 Auto Update Login Unlock"
- **Triggers**: 
  - User login (1-minute delay)
  - Workstation unlock (1-minute delay)

Both tasks:
- Run with **highest privileges** (no UAC prompts)
- Have a **3-hour execution limit**
- Use **IgnoreNew** policy (won't start if already running)
- Include **retry logic** (3 attempts, 15-minute intervals)

### Manual Task Management

```powershell
# View task status
Get-ScheduledTask -TaskName "Win11 Auto Update Daily"

# Run task manually
schtasks /Run /TN "Win11 Auto Update Daily"

# Disable/Enable tasks
Disable-ScheduledTask -TaskName "Win11 Auto Update Daily"
Enable-ScheduledTask -TaskName "Win11 Auto Update Daily"
```

## 📊 Update Phases

The system processes updates in phases, continuing even if one phase fails:

1. **Windows Update** - System updates, security patches, drivers
2. **Chocolatey** - Package manager updates (installs Chocolatey if missing)
3. **Winget** - Microsoft's package manager and Store apps
4. **npm** - Node.js global packages (if installed)
5. **pip** - Python packages for all detected interpreters
6. **System Cleanup** - DISM cleanup, temp files, recycle bin, caches

Each phase:
- Has independent error handling
- Logs detailed results
- Can be individually enabled/disabled
- Includes timeout protection

## 🔄 Reboot Handling

The system intelligently manages reboots:

- **Active Hours Respect**: Won't reboot during configured active hours
- **Automatic Scheduling**: Can schedule reboots for after active hours
- **User Notification**: Shows toast notifications about pending reboots
- **Safety Delays**: 2-minute warning before automatic reboots
- **Override Options**: Force immediate reboot if needed

Reboot behavior is controlled by:
- `AllowReboot`: Enable/disable automatic reboots
- `RebootOutsideActiveHours`: Schedule reboots outside active hours
- `ActiveHoursStart`/`ActiveHoursEnd`: Define your active hours

## 📝 Logging

### Log Locations

1. **Primary**: `%USERPROFILE%\Desktop\logs\`
2. **Fallback**: `C:\ProgramData\Win11AutoMaintenance\logs\`

### Log Files

- `auto-update-YYYYMMDD-HHMMSS.log` - Detailed execution logs
- `auto-update-last-summary.json` - Machine-readable summary
- `setup-YYYYMMDD-HHMMSS.log` - Setup process logs

### Log Content

Each log includes:
- Timestamp for every operation
- System information (OS version, user, elevation status)
- Detailed phase execution results
- Error messages with context
- Performance metrics and timing
- Configuration snapshot

### Log Retention

Logs older than `LogRetentionDays` (default: 14) are automatically cleaned up.

## 🔒 Security & Privacy

### Security Features

- **Principle of Least Privilege**: Only elevates when necessary
- **Input Validation**: All configuration inputs are validated
- **Safe Defaults**: Conservative settings prevent accidental damage
- **Mutex Locking**: Prevents concurrent execution
- **Secure Downloads**: Uses HTTPS for all package sources
- **Code Signing**: Scripts can be signed for additional security

### Privacy

- **No Data Collection**: System doesn't send any data externally
- **Local Logging**: All logs stay on your machine
- **No Secrets Exposure**: Sensitive information isn't logged
- **Transparent Operation**: All actions are logged and visible

## 🔧 Troubleshooting

### Common Issues

#### "Execution Policy" Error
```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force
```

#### "PSWindowsUpdate Module" Issues
```powershell
# Reinstall the module
Uninstall-Module PSWindowsUpdate -Force
Install-Module PSWindowsUpdate -Force -AllowClobber
```

#### "Task Not Running" Issues
```powershell
# Check task status
Get-ScheduledTask -TaskName "Win11 Auto Update Daily" | Select Name, State

# Check task history in Task Scheduler GUI
taskschd.msc
```

#### "Network Connectivity" Issues
```powershell
# Test network connectivity
Test-NetConnection windowsupdate.microsoft.com -Port 443
```

#### "Chocolatey Installation" Issues
```powershell
# Manual Chocolatey install
Set-ExecutionPolicy Bypass -Scope Process -Force
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
iex ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
```

### Getting Help

1. **Check Logs**: Always check the detailed logs first
2. **Dry Run**: Use `.\scripts\WIN11-AUTO-UPDATE.ps1 -WhatIf` to test
3. **Verbose Mode**: Enable verbose logging in configuration
4. **Task History**: Check Task Scheduler history for scheduled runs

### Debug Mode

Run with detailed output:
```powershell
# Import modules manually and test
Import-Module .\scripts\lib\Common.psm1 -Force
Start-Logger -LogPrefix "debug"
Test-Network -Verbose
```

## 🗑️ Uninstall

To remove the system:

1. **Run the uninstall script**:
   ```powershell
   .\scripts\uninstall.ps1
   ```

2. **Complete removal** (optional):
   ```powershell
   .\scripts\uninstall.ps1 -Purge -RemoveModules
   ```

This will:
- Remove scheduled tasks
- Clean up ProgramData directories
- Optionally remove installed modules
- Optionally remove the repository folder

## 🤝 Advanced Usage

### Custom Configurations

Create user-specific config overrides:
```json
// config/auto-update.user.json
{
  "AllowReboot": true,
  "ActiveHoursStart": "09:00",
  "ActiveHoursEnd": "18:00"
}
```

### Integration with Other Tools

The system provides JSON summaries for integration:
```powershell
$summary = Get-Content "$env:USERPROFILE\Desktop\logs\auto-update-last-summary.json" | ConvertFrom-Json
if (-not $summary.OverallSuccess) {
    # Handle failures
}
```

### Custom Package Sources

Add custom Chocolatey or Winget sources before running updates:
```powershell
# Add custom Chocolatey source
choco source add -n=MySource -s=https://my-repo/chocolatey

# Add custom Winget source
winget source add MySource https://my-repo/winget
```

## 📈 Performance

- **Average Runtime**: 15-30 minutes for full update cycle
- **Network Usage**: Varies by available updates
- **CPU Impact**: Low priority processes, minimal impact during active hours
- **Disk Usage**: Cleanup phases typically free 100MB-1GB of space

## 🗺️ Roadmap

Future enhancements planned:
- **App Launcher**: Windows equivalent of macOS dynamic app launcher
- **GUI Configuration**: Easy configuration management
- **Update Notifications**: More detailed progress notifications  
- **Rollback Support**: Ability to rollback problematic updates
- **Profile Management**: Multiple configuration profiles

## 📄 License

This Windows 11 Auto-Maintenance system is provided as-is for educational and practical use. Feel free to modify and distribute according to your needs.

---

**Created**: September 2025  
**Compatibility**: Windows 11 with PowerShell 5.1+  
**Architecture**: Modular PowerShell with Task Scheduler integration  

**🎉 Hands-off Windows 11 maintenance made simple!**