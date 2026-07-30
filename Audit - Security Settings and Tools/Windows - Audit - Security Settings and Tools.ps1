<#
    .SYNOPSIS 
        Audits multiple areas of windows to ensure security settings are being applied. Results are saved to Security Audit Field.
    .NOTES 
        Min OS: Windows 10 1809+ 
        Context: SYSTEM
        Exit Codes: 0=Success
#>


# Password Complexity Audit
#-----------------------------------------------------------#
secedit /export /cfg "$Env:temp\secpol.cfg"
$passAudit = (Get-Content $Env:temp\secpol.cfg).StartsWith('PasswordComplexity') | Where-Object {$_ -eq $true}
rm -force "$Env:temp\secpol.cfg" -confirm:$false


# Check Firewall Status
#-----------------------------------------------------------#
$fireStatus = (Get-Service -Name MpsSvc).Status


# Check Firewall Profiles
#-----------------------------------------------------------#
# $fireProfile = Get-NetFirewallProfile | Select-Object Name, Enabled


# Lockout Time (in seconds)
#-----------------------------------------------------------#
$lockTime = (Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System).InactivityTimeoutSecs


# Report UAC Status
#-----------------------------------------------------------#
$uacStatus = (Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System).EnableLUA


# Format Information
$passAuditDisplay = if ($passAudit) { "Enabled" } else { "Disabled" }
$uacStatusDisplay = if ($uacStatus -eq 1) { "Enabled" } else { "Disabled" }
$lockoutStatus = if ($lockTime) { "Enabled" } else { "Disabled" }

# Notify that the script is checking if the USB Mass Storage Driver service is enabled.
# Write-Host -Object "Checking if the USB Mass Storage Driver service is enabled."

try {
    $USBService = Get-Service -Name "USBStor" -ErrorAction Stop
}
catch {
    Write-Host -Object "[Error] $($_.Exception.Message)"
    $ExitCode = 1
}


# If the USB Mass Storage Driver service was not found, print an error message and exit.
if (!$USBService) {
    # Write-Host -Object "[Error] Accessing the 'USB Mass Storage Driver' service status."
    $usbStatus = "Unable to Determine"
}

# Check for Read-Only mode
$ReadOnly = $false
$RegPath = "HKLM:\SYSTEM\CurrentControlSet\Control\StorageDevicePolicies"
if (Test-Path $RegPath) {
    $WriteProtect = (Get-ItemProperty -Path $RegPath -Name "WriteProtect" -ErrorAction SilentlyContinue).WriteProtect
    if ($WriteProtect -eq 1) {
        $ReadOnly = $true
    }
}


# Notify that the script is checking if the USB Mass Storage Driver is disabled via the registry.
# Write-Host -Object "Checking if the USB Mass Storage Driver is disabled via the registry."

# Check if the registry path for the USB Mass Storage Driver exists.
if (!(Test-Path -Path "Registry::HKEY_LOCAL_MACHINE\System\CurrentControlSet\Services\USBSTOR")) {
    # Write-Host -Object "[Error] The 'USB Mass Storage Driver' Service is missing it's registry key."
    $usbStatus = "Unable to Determine"
    }

# Get the registry value for the USB Mass Storage Driver service start type.
$USBRegKey = Get-ItemProperty -Path "Registry::HKEY_LOCAL_MACHINE\System\CurrentControlSet\Services\USBSTOR" -Name "Start" | Select-Object -ExpandProperty Start

# Notify that the script is checking if USB is disabled via group policy.
# Write-Host -Object "Checking if USB is disabled via group policy."

# Check if the group policy registry path for removable usb devices exists.
if (Test-Path -Path "Registry::HKEY_LOCAL_MACHINE\Software\Policies\Microsoft\Windows\RemovableStorageDevices\{53f5630d-b6bf-11d0-94f2-00a0c91efb8b}" -ErrorAction SilentlyContinue) {
    $USBPolicyRegKey = Get-ItemProperty -Path "Registry::HKEY_LOCAL_MACHINE\Software\Policies\Microsoft\Windows\RemovableStorageDevices\{53f5630d-b6bf-11d0-94f2-00a0c91efb8b}"

    # If all group policy settings deny read, write, and execute access, set the USB policy status to "Disabled".
    if ($USBPolicyRegKey.Deny_Read -eq 1 -and $USBPolicyRegKey.Deny_Write -eq 1 -and $USBPolicyRegKey.Deny_Execute -eq 1) {
        $USBPolicy = "Disabled"
    }
}

# Check if the group policy registry path for all removable storage devices exists.
if (Test-Path -Path "Registry::HKEY_LOCAL_MACHINE\Software\Policies\Microsoft\Windows\RemovableStorageDevices" -ErrorAction SilentlyContinue) {
    $USBPolicyRegKey = Get-ItemProperty -Path "Registry::HKEY_LOCAL_MACHINE\Software\Policies\Microsoft\Windows\RemovableStorageDevices"

    # If group olicy is set to deny all removable devices, set the USB policy status to "Disabled".
    if ($USBPolicyRegKey.Deny_All -eq 1) {
        $USBPolicy = "Disabled"
    }

}

try {
    # If the USB service is disabled, the registry value indicates it is disabled, or the group policy disables it, set the custom field to "Disabled".
    if ($USBService.StartType -eq "Disabled" -or $USBRegKey -eq 4 -or $USBPolicy -eq "Disabled") {
      # Write-Host -Object "`nUSB is currently disabled.`n"
      $usbStatus = "Disabled"
    }
    elseif ($ReadOnly) {
        $usbStatus = "Read-Only"
    }
    else {
        # If none of the conditions indicate the USB is disabled, set the custom field to "Enabled".
        # Write-Host -Object "`nUSB is currently enabled.`n"
        $usbStatus = "Enabled"
    }
}
catch {
    # Catch any exceptions that occur and print an error message.
    Write-Host "[Error] $($_.Exception.Message)"
    $ExitCode = 1
}

Ninja-Property-Set passwordComplexity $passAuditDisplay
Ninja-Property-Set firewallStatus $fireStatus
Ninja-Property-Set idleLockoutStatus $lockoutStatus
Ninja-Property-Set idleLockoutTime $lockTime
Ninja-Property-Set uacStatus $uacStatusDisplay
Ninja-Property-Set usbStatus $usbStatus


# Security App Audits
#-----------------------------------------------------------#


# Crowdstrike Install Status
#-----------------------------------------------------------#
$CSInstall = Get-Package "CrowdStrike Windows Sensor" -ErrorAction SilentlyContinue
if ($CSInstall) {
    Ninja-Property-Set crowdstrikeFalconInstalled "Yes"
    
    $csVersion = (Get-Package "Crowdstrike Windows Sensor").Version
    Ninja-Property-Set crowdstrikeWindowsSensorVersion "$csVersion"
} else {
    Ninja-Property-Set crowdstrikeFalconInstalled "No"
}

# Crowdstrike Service Status
#-----------------------------------------------------------#
$ServiceName = "CSFalconService"
try {
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    switch ($svc.Status) {
        'Running'      { $falcon_status = "Running" }
        'Stopped'      { $falcon_status = "Not Running" }
        'StartPending' { $falcon_status = "Not Running" }
        'StopPending'  { $falcon_status = "Not Running" }
        'Paused'       { $falcon_status = "Not Running" }
        default        { $falcon_status = "Unknown" }
    }
}
catch {
    $falcon_status = "Not Installed"
}
Ninja-Property-Set falconSensorStatus "$falcon_status"


# CyberCNS Install Status
#-----------------------------------------------------------#
$CCNSInstall = Get-Package "CyberCNS Agent" -ErrorAction SilentlyContinue
if ($CCNSInstall) {
    Ninja-Property-Set cyberCNSInstalled "Yes"
} else {
    Ninja-Property-Set cyberCNSInstalled "No"
}


# Todyl Install Status
#-----------------------------------------------------------#
$TodylInstall = Get-Package "SGN Connect" -ErrorAction SilentlyContinue
if ($TodylInstall) {
    Ninja-Property-Set todylInstalled "Yes"
} else {
    Ninja-Property-Set todylInstalled "No"
}


# Todyl Service Status
#-----------------------------------------------------------#
$CSService = Get-Service SGNAgentV2 -ErrorAction SilentlyContinue
if ($CSService) {
    Ninja-Property-Set todylStatus "Running"
} else {
    Ninja-Property-Set todylStatus "Not Running"
}


# MalwareBytes | Threatdown Install Status
#-----------------------------------------------------------#
$MWBInstall = Get-Package "Threatdown Endpoint Agent" -ErrorAction SilentlyContinue
if ($MWBInstall) {
    Ninja-Property-Set malwarebytesInstalled "Yes"
} else {
    Ninja-Property-Set malwarebytesInstalled "No"
}


# SentinelOne Install Status
#-----------------------------------------------------------#
$s1Install = Get-Package "Sentinel Agent" -ErrorAction SilentlyContinue
if ($s1Install) {
    Ninja-Property-Set sentineloneInstalled "Yes"
} else {
    Ninja-Property-Set sentineloneInstalled "No"
}


# DNSFilter Agent Install Status
#-----------------------------------------------------------#
$DNSFilterInstall = Get-Package "DNSFilter Agent" -ErrorAction SilentlyContinue
if ($DNSFilterInstall) {
    Ninja-Property-Set dnsFilterInstalled "Yes"
} else {
    Ninja-Property-Set dnsFilterInstalled "No"
}


# Sophos Endpoint Agent Install Status
#-----------------------------------------------------------#
$SophosInstall = Get-Package "Sophos Endpoint Agent" -ErrorAction SilentlyContinue
if ($SophosInstall) {
    Ninja-Property-Set sophosInstalled "Yes"
} else {
    Ninja-Property-Set sophosInstalled "No"
}


# Check for assigned_user file and assign the user
#-----------------------------------------------------------#
if (Test-Path "C:\ProgramData\weylandcorp\assigned_user.txt") {
    Write-Host "Found assign_user file, updating NinjaOne..."
    
    # Read the raw data
    $RawData = Get-Content "C:\ProgramData\weylandcorp\assigned_user.txt"
    
    # Print it to the RMM console
    $RawData | ForEach-Object { Write-Host "  > $_" -ForegroundColor Cyan }
    
    # OPTIONAL: Parse the data into script variables
    $UserAsset = ($RawData | Where-Object { $_ -match "^Input1=" }) -replace "^Input1=",""
    $UserEmail = ($RawData | Where-Object { $_ -match "^Input2=" }) -replace "^Input2=",""
    
    Ninja-Property-Set assignedUserFullName "$UserAsset"
    Ninja-Property-Set assignedUserEmail "$UserEmail"

    # IMPORTANT: Delete the file so PII isn't left sitting on the drive
    Remove-Item "C:\ProgramData\weylandcorp\assigned_user.txt" -Force
} else {
    Write-Warning "The assigned_user file was not found, not updating assignment info."
}

# Calculate uptime
#-----------------------------------------------------------#
$lastBoot    = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
$uptimeDays  = [math]::Round(((Get-Date) - $lastBoot).TotalDays)
Ninja-Property-Set uptime "$uptimeDays"


# Timestamp report
#-----------------------------------------------------------#
$tz = (Get-TimeZone).StandardName
$abbr = (Get-TimeZone).Id -replace '.*\(|\).*'   # crude abbreviation
$now  = "{0} {1}" -f (Get-Date -Format "ddd MMM dd HH:mm:ss"), $abbr + " " + (Get-Date -Format "yyyy")

Ninja-Property-Set lastAuditDatetime "$now"
