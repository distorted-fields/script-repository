#!/usr/bin/env bash
# =============================================================
# Purpose: macOS Security Audit 
# =============================================================

# Helpers
# =============================================================
read_managed_or_default() {
  local domain="$1"; local key="$2"; local ch="$3"; local val=""
  if /usr/bin/defaults read "/Library/Managed Preferences/${domain}" "$key" >/dev/null 2>&1; then
    val=$(/usr/bin/defaults read "/Library/Managed Preferences/${domain}" "$key" 2>/dev/null)
  else
    if [[ "$ch" == "yes" ]]; then
      val=$(/usr/bin/defaults -currentHost read "$domain" "$key" 2>/dev/null)
    else
      val=$(/usr/bin/defaults read "$domain" "$key" 2>/dev/null)
    fi
  fi
  echo "$val"
}
# =============================================================
echo ""
echo "======= macOS Security Audit - Settings ======="
# =============================================================

# Firewall 
# =============================================================
fw_cli_state=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>/dev/null)
if echo "$fw_cli_state" | grep -qi "enabled"; then
  FIREWALL="Enabled"
else
  gs=$(/usr/bin/defaults read /Library/Preferences/com.apple.alf globalstate 2>/dev/null)
  [[ "$gs" =~ ^[12]$ ]] && FIREWALL="Enabled" || FIREWALL="Disabled"
fi

echo "Firewall: $FIREWALL"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set firewallStatus "$FIREWALL" > /dev/null 2>&1
# =============================================================

# Gatekeeper
# =============================================================
GATEKEEPER=$( /usr/sbin/spctl --status 2>/dev/null | grep -q "enabled" && echo "Enabled" || echo "Disabled" )

echo "Gatekeeper: $GATEKEEPER"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set uacStatus "$GATEKEEPER" > /dev/null 2>&1
# =============================================================

# Idle Screen Timeout (effective lock)
# =============================================================
askForPassword=$(read_managed_or_default "com.apple.screensaver" "askForPassword" "no")
askForPasswordDelay=$(read_managed_or_default "com.apple.screensaver" "askForPasswordDelay" "no")

# idleTime is returned in SECONDS by com.apple.screensaver — do not convert
idleTime=$(read_managed_or_default "com.apple.screensaver" "idleTime" "yes")

# pmset returns display sleep in MINUTES — convert to seconds for comparison
displaySleepMin=$(/usr/bin/pmset -g | awk '/displaysleep/{print $2}' 2>/dev/null)
[[ -z "$displaySleepMin" ]] && displaySleepMin=0
displaySleepSec=$(( displaySleepMin * 60 ))

# Sanitise — default unset values to 0
[[ -z "$askForPassword" ]]      && askForPassword=0
[[ -z "$askForPasswordDelay" ]] && askForPasswordDelay=0
[[ -z "$idleTime" ]]            && idleTime=0

effectiveLockSeconds=0

if [[ "$askForPassword" -eq 1 ]]; then
  if [[ "$idleTime" -eq 0 && "$displaySleepSec" -eq 0 ]]; then
    # Neither constraint is set — no effective lock
    effectiveLockSeconds=0

  elif [[ "$idleTime" -eq 0 ]]; then
    # Only display sleep is set — it drives the lock
    effectiveLockSeconds=$(( displaySleepSec + askForPasswordDelay ))

  elif [[ "$displaySleepSec" -eq 0 ]]; then
    # Only screensaver idle time is set — it drives the lock
    # askForPasswordDelay does not apply here
    effectiveLockSeconds=$idleTime

  else
    # Both are set — whichever fires first drives the lock
    if (( idleTime <= displaySleepSec )); then
      # Screensaver fires first — delay does not apply
      effectiveLockSeconds=$idleTime
    else
      # Display sleep fires first — delay applies
      effectiveLockSeconds=$(( displaySleepSec + askForPasswordDelay ))
    fi
  fi
fi

if [[ "$askForPassword" -eq 1 && "$effectiveLockSeconds" -gt 0 ]]; then
  IDLE_STATUS="Enabled"
  IDLE_SECONDS="$effectiveLockSeconds"
else
  IDLE_STATUS="Disabled"
  IDLE_SECONDS="0"
fi

echo "Idle Screen Timeout: $IDLE_STATUS (${IDLE_SECONDS} seconds)"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set idleLockoutStatus "$IDLE_STATUS" > /dev/null 2>&1
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set idleLockoutTime "${IDLE_SECONDS}" > /dev/null 2>&1
# =============================================================

# Disk Encryption (FileVault)
# =============================================================
DISK_ENCRYPTION=$( /usr/bin/fdesetup status | grep -q "On" && echo "Enabled" || echo "Disabled" )  

echo "Disk Encryption (FileVault): $DISK_ENCRYPTION"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set encryptionStatus "$DISK_ENCRYPTION" > /dev/null 2>&1
# =============================================================

# Check SIP Status
# =============================================================
current_sip_status=$(csrutil status | awk '{print $NF}' | tr -d '.')

echo "SIP Status: $current_sip_status"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set sipStatus "$current_sip_status" > /dev/null 2>&1
# =============================================================

# Find My Mac Status
# =============================================================
result="Unlocked"

if [ -e /Library/Preferences/com.apple.FindMyMac.plist ]; then
    fmm_enabled=$(defaults read /Library/Preferences/com.apple.FindMyMac.plist FMMEnabled 2>/dev/null)
    
    if [ "$fmm_enabled" == "1" ]; then
        result="Unlocked"
    elif [ -e /Library/Preferences/com.apple.icloud.managed.plist ]; then
        fmm_disabled=$(defaults read /Library/Preferences/com.apple.icloud.managed.plist DisableFMMiCloudSetting 2>/dev/null)
        if [ "$fmm_disabled" == "True" ]; then
            result="Disabled and Locked"
        fi
    fi
fi

echo "Find My Mac Status: $result"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set findMyMacStatus "$result" > /dev/null 2>&1
# =============================================================

# iCloud Account
# =============================================================
loggedInUser=$(stat -f%Su /dev/console)
if [ -e /Users/$loggedInUser/Library/Preferences/MobileMeAccounts.plist ]; then
  icloudaccount=$( defaults read /Users/$loggedInUser/Library/Preferences/MobileMeAccounts.plist Accounts | grep AccountID | cut -d '"' -f 2)
  if [ -z "$icloudaccount" ]; then
    result="No Accounts Signed In"
  else
    result="$icloudaccount"
  fi
else
  result="No Accounts Signed In"
fi

echo "iCloud Account: $result"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set icloudAccount $result > /dev/null 2>&1
# =============================================================

# Local Users
# =============================================================
user_list=()

for username in $(/usr/bin/dscl . list /Users UniqueID | awk '$2 > 500 {print $1}'); do
    if [[ $(/usr/sbin/dseditgroup -o checkmember -m "$username" admin 2>/dev/null | grep "^yes") ]]; then
    	user_list+=("${username} - Admin")
    else
        user_list+=("${username} - Standard")
    fi
done

echo "Local Users:"
printf '%s\n' "${user_list[@]}"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set localUsers "$(printf '%s\n' "${user_list[@]}")" > /dev/null 2>&1
# =============================================================

# Last Password Date
# =============================================================
UserHome="/Users/`stat -f '%Su' /dev/console`"
DaysSinceChange=$(( ( `date +%s` - `dscl . read ${UserHome} | grep -A 1 passwordLastSetTime | grep -Eo '[0-9]{10,25}'` ) / 86400 ))

echo "Password for $UserHome was last set (in days): $DaysSinceChange"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set passwordAge "$DaysSinceChange" > /dev/null 2>&1
# =============================================================
last_expired=$(pwpolicy getaccountpolicies | grep -A 1 policyAttributeNewPasswordRequiredTime | grep -Eo '[0-9]{10,25}')
readable_date=$(date -r $last_expired)
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set newPasswordRequiredDate "$readable_date" > /dev/null 2>&1
# =============================================================

# =============================================================
echo ""
echo ""
echo "======= macOS Security Audit - Apps ======="
# =============================================================

# CyberCNS
# =============================================================
if launchctl list | grep -q "com.CyberCNSAgent.AgentService"; then
  cyberCNS_status="Yes"
else
  cyberCNS_status="No"
fi
echo "CyberCNS: $cyberCNS_status"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set cyberCNSInstalled "$cyberCNS_status" > /dev/null 2>&1
# =============================================================

# Crowdstrike
# =============================================================
falcon_status=""

if launchctl list | grep -q "X9E956P446.com.crowdstrike.falcon.Agent"; then
    agent_output=$(sudo /Applications/Falcon.app/Contents/Resources/falconctl stats agent_info 2>/dev/null)

    agent_id=$(echo "$agent_output" | awk '/agentID:/ {print $2}')

    if [ -z "$agent_id" ] || [ "$agent_id" == "00000000-0000-0000-0000-000000000000" ]; then
        falcon_installed="No"
        falcon_version=""
        falcon_status=""
    else
        falcon_installed="Yes"
        falcon_version=$(echo "$agent_output" | awk '/version:/ {print $2}')

        operational=$(echo "$agent_output" | awk '/Sensor operational:/ {print tolower($3)}')
        status=$(echo "$agent_output" | awk '/Sensor status:/ {print tolower($3)}')

        if [ "$operational" == "true" ] && [ "$status" == "loaded" ]; then
            falcon_status="Running"
        else
            falcon_status="Not Running"
        fi
    fi
else
    falcon_installed="No"
    falcon_version="N/A"
    falcon_status="Not Running"
fi

echo "Falcon Installed: $falcon_installed"
echo "Falcon Version:   $falcon_version"
echo "Falcon Status:    $falcon_status"

/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set crowdstrikeFalconInstalled "$falcon_installed" > /dev/null 2>&1
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set falconAgentVersion "$falcon_version" > /dev/null 2>&1
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set falconSensorStatus "$falcon_status" > /dev/null 2>&1
# =============================================================

# DNS Filter
# =============================================================
if launchctl list | grep -q "com.dnsfilter.agent.macos.helper"; then
  dnsfilter_status="Yes"
else
  dnsfilter_status="No"
fi
echo "DNS Filter: $dnsfilter_status"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set dnsFilterInstalled "$dnsfilter_status" > /dev/null 2>&1
# =============================================================

# Malwarebytes
# =============================================================
if launchctl list | grep -q "com.malwarebytes.ncep"; then
  mwb_status="Yes"
else
  mwb_status="No"
fi
echo "Malwarebytes: $mwb_status"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set malwarebytesInstalled "$mwb_status" > /dev/null 2>&1
# =============================================================

# Sentinel One
# =============================================================
if launchctl list | grep -q "com.sentinelone.sentineld"; then
  s1_status="Yes"
else
  s1_status="No"
fi
echo "Sentinel One: $s1_status"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set sentineloneInstalled "$s1_status" > /dev/null 2>&1
# =============================================================

# Sophos
# =============================================================
if launchctl list | grep -q "com.sophos"; then
  sophos_status="Yes"
else
  sophos_status="No"
fi
echo "Sophos: $sophos_status"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set sophosInstalled "$sophos_status" > /dev/null 2>&1
# =============================================================

# Todyl
# =============================================================
if launchctl list | grep -q "com.todyl"; then
  todyl_installed="Yes"
  echo "Todyl: $todyl_installed"
  
  todyl_install_results=$(/usr/local/bin/elastic-agent status)
  echo "Todyl Status:"
  echo "$todyl_install_results"
  /Applications/NinjaRMMAgent/programdata/ninjarmm-cli set todylStatus "$todyl_install_results" > /dev/null 2>&1
  
  
  app_executable=$(file "/Applications/SGN Connect.app/Contents/MacOS/SGN Connect" | awk '{ print $NF }')
  if [[ "$app_executable" == *"x86_64"* ]]; then
    arch_result="Intel - $app_executable"
  else
    arch_result="Apple Silicon - $app_executable"
  fi
  echo "Todyl Arch Support: $arch_result"
  /Applications/NinjaRMMAgent/programdata/ninjarmm-cli set todylArchSupport "$arch_result" > /dev/null 2>&1 
else
  todyl_installed="No"
fi

echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set todylInstalled "$todyl_installed" > /dev/null 2>&1
# =============================================================


# =============================================================
echo ""
echo ""
echo "======= macOS Security Audit - MDM ======="
# =============================================================

# Profiles
# =============================================================
profiles=$(profiles show | grep "attribute: name:" | awk -F'name: ' '{print $2}')
profiles=$(printf '%s\n' "$profiles" | sort)

echo "Installed Profiles:"
echo "$profiles"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set installedMdmProfiles "$profiles" > /dev/null 2>&1
# =============================================================

# MDM Status
# =============================================================
mdm_details=$(sudo profiles status -type enrollment)
ade_status=$(echo "$mdm_details" | grep "Enrolled via DEP" | awk '{print $4}')
mdm_url=$(echo "$mdm_details" | grep "MDM server" | awk '{print $3}')
# =============================================================
if [[ "$mdm_url" == *"ninjarmm"* ]]; then
    mdm_server="NinjaOne"
elif [[ "$mdm_url" == *"jamf"* ]]; then
    mdm_server="Jamf"
else
    if [[ "$mdm_url" == "" ]]; then
      mdm_server="None"
    else
      mdm_server="Other"
    fi
fi

echo "MDM Server: $mdm_server"
echo "ADE Status: $ade_status"
echo "MDM URL: $mdm_url"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set mdmServer $mdm_server > /dev/null 2>&1
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set mdmAdeStatus $ade_status > /dev/null 2>&1
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set mdmUrl $mdm_url > /dev/null 2>&1
# =============================================================

# =============================================================
echo ""
echo ""
echo "======= macOS Security Audit - Other ======="
# =============================================================

# DDM Status
# =============================================================
PLIST="/var/db/softwareupdate/SoftwareUpdateDDMStatePersistence.plist"
if [[ -f "$PLIST" ]]; then
    RAW=$(/usr/bin/defaults read "$PLIST" 2>/dev/null || true)
    TARGET_VERSION=$(printf "%s\n" "$RAW" | awk -F'"' '/TargetOSVersion/ {print $2; exit}')
else
    TARGET_VERSION="Unknown"
fi

echo "Target DDM Version: $TARGET_VERSION"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set reportedDdmTargetVersion "$TARGET_VERSION" > /dev/null 2>&1
# =============================================================

# Last SUMacControllerError from install.log
# =============================================================
LOG="/var/log/install.log"

# Get the last line that includes a SUMacControllerError Code
line=$(grep "SUMacControllerError Code=" "$LOG" 2>/dev/null | tail -1)

if [[ -z "$line" ]]; then
  lastSumacErrorTime="None"
  lastSumacErrorCode="None"
else
  # Timestamp is first two fields: date and time
  lastSumacErrorTime=$(echo "$line" | awk '{print $1, $2}')
  # Error code is the first token after SUMacControllerError Code=
  lastSumacErrorCode=$(echo "$line" | awk -F"SUMacControllerError Code=" '{print $2}' | awk '{print $1}')
fi

echo "Last SUMacControllerError time: $lastSumacErrorTime"
echo "Last SUMacControllerError code: $lastSumacErrorCode"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set sumacLastErrorTimestamp "$lastSumacErrorTime" > /dev/null 2>&1
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set sumacLastErrorCode "$lastSumacErrorCode" > /dev/null 2>&1
# =============================================================

# Calculate uptime
# =============================================================
get_uptime_days() {
    boot_time=$(sysctl -n kern.boottime | sed -n 's/.sec = \([0-9]\{1,10\}\).*/\1/p' | sed -e 's|{||g')
    current_time=$(date +%s)

    diff_seconds=$((current_time - boot_time))
    days=$((diff_seconds / 86400))

    echo "$days"
}

# Execute
daysValue=$(get_uptime_days)

echo "Up for $daysValue day(s)"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set uptime "$daysValue" > /dev/null 2>&1
# =============================================================

# Get Wake For Network Access
# =============================================================
# networkoversleep is the key for "Wake for network access"
status_bit=$(pmset -g | grep networkoversleep | awk '{print $2}')

# Check the variable and assign "on" or "off"
if [ "$status_bit" -eq 1 ]; then
    wake_status="on"
else
    wake_status="off"
fi

# Example usage of the variable
echo "Wake for network access is currently: $wake_status"
echo ""
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set wakeOnNetworkStatus "$wake_status" > /dev/null 2>&1
# =============================================================

# =============================================================
# Timestamp report
# =============================================================
reportTime=$(date)
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set lastAuditDatetime "$reportTime"  > /dev/null 2>&1
contactTime=$(date +%s)
/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set lastContact "$contactTime" > /dev/null 2>&1