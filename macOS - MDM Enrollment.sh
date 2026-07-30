#!/usr/bin/env bash
# =============================================================
# Purpose: Enroll Devices into NinjaOne MDM via scheduled NinjaOne task
# =============================================================
set -euo pipefail
# =============================================================


# Configuration
# =============================================================
help_link=""
ninjaone_profile_url=""



# =============================================================
dialog="/usr/local/bin/dialog"
loggedInUser=$(/bin/ls -l /dev/console | /usr/bin/awk '{ print $3 }')
NINJA_CLI="/Applications/NinjaRMMAgent/programdata/ninjarmm-cli"



# Setup
# =============================================================
logFile="/usr/local/weylandcorp/mdm-enrollment.log"
[ -f "$logFile" ] && rm "$logFile"


# Utility Functions
# =============================================================
function log(){
    /bin/echo "$(/bin/date +"%m-%d-%Y %H:%M:%S") $1" | tee -a "$logFile"
}

function logging_header(){
    /bin/echo "--------------------------- New Run ---------------------------" >> "$logFile"
    /bin/echo "Current User: $loggedInUser" >> "$logFile"
    /bin/echo "--------------------------- System Info ---------------------------" >> "$logFile"
    /usr/bin/sw_vers >> "$logFile"
    /bin/echo "MDM Status: ${mdm_enrolled_device}" >> "$logFile"
    /bin/echo "MDM Profile ID: ${current_mdm_profile_id}" >> "$logFile"
    /bin/echo "--------------------------- Migration Results ---------------------------" >> "$logFile"
}

function dialog_command(){
    echo "$1" >> "/var/tmp/dialog.log"
}

function ninja_set(){
    "$NINJA_CLI" set "$1" "$2" > /dev/null 2>&1 || log "WARN: Failed to set Ninja field $1"
}

function get_mdm_status(){
    /usr/bin/profiles status -type enrollment 2>/dev/null | /usr/bin/sed -n 's/MDM enrollment: //p' || true
}

function terminate_process_tree(){
    local parent_pid="$1"
    local child_pids

    child_pids=$(/usr/bin/pgrep -P "$parent_pid" 2>/dev/null || true)
    for child_pid in $child_pids; do
        terminate_process_tree "$child_pid"
    done

    /bin/kill "$parent_pid" 2>/dev/null || true
}

function run_with_timeout(){
    local timeout_seconds="$1"
    shift
    local elapsed=0
    local command_pid

    "$@" &
    command_pid=$!

    while /bin/kill -0 "$command_pid" 2>/dev/null; do
        if [ "$elapsed" -ge "$timeout_seconds" ]; then
            terminate_process_tree "$command_pid"
            wait "$command_pid" 2>/dev/null || true
            return 124
        fi

        sleep 1
        elapsed=$((elapsed + 1))
    done

    wait "$command_pid"
}

function remove_mdm_profiles(){
    local identifier_remove_exit=0
    local forced_remove_exit=0

    if [ -n "${current_mdm_profile_id}" ]; then
        /usr/bin/profiles remove -identifier "${current_mdm_profile_id}" || identifier_remove_exit=$?
        if [ "$identifier_remove_exit" -ne 0 ]; then
            log "WARN: Identifier-based MDM profile removal returned exit code ${identifier_remove_exit}; continuing to validate enrollment status"
        fi
    else
        log "WARN: No MDM profile identifier found; skipping identifier-based removal"
    fi

    /usr/bin/profiles remove -forced -all || forced_remove_exit=$?
    if [ "$forced_remove_exit" -ne 0 ]; then
        log "WARN: Forced profile removal returned exit code ${forced_remove_exit}; continuing to validate enrollment status"
    fi

    return 0
}

function wait_for_mdm_unenrollment(){
    local timeout_seconds="$1"
    local removal_pid="${2:-}"
    local elapsed_tenths=0
    local timeout_tenths=$((timeout_seconds * 10))

    while [ "$elapsed_tenths" -lt "$timeout_tenths" ]; do
        mdm_enrolled_device=$(get_mdm_status)
        if [[ "${mdm_enrolled_device}" != *"Yes"* ]]; then
            if [ -n "$removal_pid" ] && /bin/kill -0 "$removal_pid" 2>/dev/null; then
                terminate_process_tree "$removal_pid"
                wait "$removal_pid" 2>/dev/null || true
            fi
            return 0
        fi

        if [ -n "$removal_pid" ] && ! /bin/kill -0 "$removal_pid" 2>/dev/null; then
            removal_pid=""
        fi

        sleep 5
        elapsed_tenths=$((elapsed_tenths + 50))
    done

    mdm_enrolled_device=$(get_mdm_status)
    [[ "${mdm_enrolled_device}" != *"Yes"* ]]
}

function close_progress_dialog(){
    local progress_pid="$1"

    dialog_command "quit:"
    wait "$progress_pid" 2>/dev/null || true
}

function install_dialog(){
    log "Installing swiftDialog..."
    local tempDir=$(/usr/bin/mktemp -d "/private/tmp/dialog.XXXXXX")
    local dialogURL
    dialogURL=$(curl --connect-timeout 10 --max-time 60 --silent --fail "https://api.github.com/repos/swiftDialog/swiftDialog/releases/latest" | awk -F '"' "/browser_download_url/ && /pkg\"/ { print \$4; exit }") || true

    if [ -z "$dialogURL" ]; then
        log "ERROR: Could not find latest swiftDialog package URL"
        rm -rf "$tempDir"
        exit 1
    fi

    if ! curl --connect-timeout 10 --max-time 300 --fail --location --silent "$dialogURL" -o "$tempDir/Dialog.pkg"; then
        log "ERROR: Failed to download swiftDialog package"
        rm -rf "$tempDir"
        exit 1
    fi

    local teamID=$(/usr/sbin/spctl -a -vv -t install "$tempDir/Dialog.pkg" 2>&1 | awk '/origin=/ {print $NF}' | tr -d '()')
    local expectedTeamID="PWA5E9TQ59"

    if [ "$teamID" = "$expectedTeamID" ]; then
        /usr/sbin/installer -pkg "$tempDir/Dialog.pkg" -target / > /dev/null
        log "swiftDialog installed successfully."
    else
        log "ERROR: swiftDialog Team ID verification failed. Aborting."
        rm -rf "$tempDir"
        exit 1
    fi
    rm -rf "$tempDir"
}

function promote_user_to_admin(){
    log "INFO: Promoting ${loggedInUser} to local administrator"
    /usr/sbin/dseditgroup -o edit -a "${loggedInUser}" -t user admin
    echo "${loggedInUser}" >> /tmp/.UsersToRemove
}

function demote_user_from_admin(){
    local demote_users=$(/bin/cat /tmp/.UsersToRemove 2>/dev/null)
    if [ -z "$demote_users" ]; then
        log "INFO: No users found to demote"
        return
    fi
    while IFS= read -r user; do
        [ -z "$user" ] && continue
        if /usr/bin/id -Gn "${user}" | /usr/bin/grep -q -w admin; then
            log "INFO: Demoting ${user} from admin"
            /usr/sbin/dseditgroup -o edit -d "${user}" -t user admin || log "WARN: Failed to demote ${user} from admin"
        else
            log "WARN: ${user} is not an admin, skipping demotion"
        fi
    done <<< "$demote_users"
    log "INFO: Demotion process completed"
    rm -f /tmp/.UsersToRemove
}

function cleanup_on_exit(){
    demote_user_from_admin
}

function show_progress_dialog(){
    : > "/var/tmp/dialog.log"

    "$dialog" \
        --bannerimage "https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true" \
        --appearance dark \
        --ignorednd \
        --moveable \
        --ontop \
        --title "MDM Enrollment Assistant" \
        --titlefont "shadow=true,size=30" \
        --message "$1" \
        --messagefont "size=14" \
        --icon "https://github.com/distorted-fields/weyland-branding-files/blob/main/random/cloud.png" \
        --progress \
        --commandfile "/var/tmp/dialog.log" \
        --button1text "Please wait.." \
        --button1disabled &>/dev/null &
    echo $!
}


# MDM Functions
# =============================================================
function unenroll_mdm(){
    if [[ "${mdm_enrolled_device}" != *"Yes"* ]]; then
        log "No MDM profile on device to remove"
        return
    fi

    log "INFO: Starting MDM unenrollment"
    # Unenroll Prompt
    dialog_pid=$(show_progress_dialog "Un-enrolling your device from your legacy MDM.")

    log "INFO: Removing MDM profiles"
    remove_mdm_profiles &
    local removal_pid=$!

    if ! wait_for_mdm_unenrollment 30 "$removal_pid"; then
        if /bin/kill -0 "$removal_pid" 2>/dev/null; then
            terminate_process_tree "$removal_pid"
            wait "$removal_pid" 2>/dev/null || true
        else
            wait "$removal_pid" 2>/dev/null || true
        fi
        log "ERROR: Timed out while removing MDM profiles"

        # Unenroll Error Prompt
        dialog_command "message: We had issues removing your existing MDM enrollment.\n\nPlease contact Help for assistance."
        dialog_command "button1text: Quit"
        dialog_command "button1: enable"
        dialog_command "progress: hide"
        wait "$dialog_pid" || true
        open "$help_link" || true
        exit 1
    fi

    wait "$removal_pid" 2>/dev/null || true

    # Unenroll Successful Prompt
    log "INFO: MDM profile removed successfully"
    close_progress_dialog "$dialog_pid"
    "$dialog" \
        --bannerimage "https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true" \
        --appearance dark \
        --ignorednd \
        --moveable \
        --ontop \
        --title "MDM Enrollment Assistant" \
        --titlefont "shadow=true,size=30" \
        --message "MDM Profile successfully removed." \
        --messagefont "size=14" \
        --icon "https://github.com/distorted-fields/weyland-branding-files/blob/main/random/cloud.png" \
        --button1text "Continue"
}

function reenroll_mdm(){

    if [ "$ade_reenrollment" = "true" ]; then
        log "INFO: Processing ADE enrollment"
        # ADE Enrollment Prompt
        "$dialog" \
            --bannerimage "https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true" \
            --appearance dark \
            --ignorednd \
            --moveable \
            --ontop \
            --width 900 \
            --height 300 \
            --title "MDM Enrollment Assistant" \
            --titlefont "shadow=true,size=30" \
            --message "Please follow the prompts from Apple that will appear to complete MDM enrollment with NinjaOne." \
            --messagefont "size=14" \
            --icon "https://github.com/distorted-fields/weyland-branding-files/blob/main/random/cloud.png" \
            --button1text "Continue"
        if ! run_with_timeout 60 /usr/bin/profiles renew -type enrollment; then
            log "WARN: ADE enrollment renewal command failed or timed out; continuing to enrollment validation"
        fi
    else
        log "INFO: Processing Device Profile enrollment"
        # Device Enrollment Prompt
        "$dialog" \
            --bannerimage "https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true" \
            --appearance dark \
            --ignorednd \
            --moveable \
            --ontop \
            --width 900 \
            --height 700 \
            --title "MDM Enrollment Assistant" \
            --titlefont "shadow=true,size=30" \
            --message "Please follow the prompts from Apple that will appear to complete MDM enrollment with NinjaOne." \
            --messagefont "size=14" \
            --icon "https://github.com/distorted-fields/weyland-branding-files/blob/main/random/cloud.png" \
            --image "https://github.com/distorted-fields/weyland-branding-files/blob/main/random/mdm-profile.png"\
            --image "https://github.com/distorted-fields/weyland-branding-files/blob/main/random/mdm-details.png"\
            --button1text "Download MDM Profile"
        if [ -z "$ninjaone_profile_url" ]; then
            log "ERROR: NinjaOne enrollment profile URL is empty"
            exit 1
        fi

        if ! curl --connect-timeout 10 --max-time 120 --fail -sL "$ninjaone_profile_url" -o "/tmp/enrollment.mobileconfig"; then
            log "ERROR: Failed to download enrollment profile"
            exit 1
        fi

        # Verify profile downloaded successfully before opening
        if [ ! -s "/tmp/enrollment.mobileconfig" ]; then
            log "ERROR: Failed to download enrollment profile"
            exit 1
        fi

        open "/tmp/enrollment.mobileconfig"
        open "x-apple.systempreferences:com.apple.Profiles-Settings.extension" || true
    fi
}

function validate_reenrollment(){
    log "INFO: Waiting for MDM enrollment..."
    local reenrolled="false"
    local timeout_seconds=120
    local poll_interval=5
    local elapsed=0

    while [ "$elapsed" -lt "$timeout_seconds" ]; do
        sleep "$poll_interval"
        elapsed=$((elapsed + poll_interval))
        mdm_enrolled_device=$(get_mdm_status)
        if [[ "${mdm_enrolled_device}" == *"Yes"* ]]; then
            reenrolled="true"
            break
        fi
        log "INFO: Not yet enrolled after ${elapsed} seconds, waiting longer..."
    done

    if [ "$reenrolled" = "true" ]; then
        log "INFO: Device successfully enrolled with NinjaOne"
        # Sucess Prompt
        "$dialog" \
            --bannerimage "https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true" \
            --appearance dark \
            --ignorednd \
            --moveable \
            --ontop \
            --title "MDM Enrollment Assistant" \
            --titlefont "shadow=true,size=30" \
            --message "Your device has been successfully updated with NinjaOne!" \
            --messagefont "size=14" \
            --icon "https://github.com/distorted-fields/weyland-branding-files/blob/main/random/cloud.png" \
            --button1text "Done"
    else
        log "ERROR: Re-enrollment failed after waiting"
        # Re-Enrollment Failure Prompt
        "$dialog" \
            --bannerimage "https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true" \
            --appearance dark \
            --ignorednd \
            --moveable \
            --ontop \
            --title "MDM Enrollment Assistant" \
            --titlefont "shadow=true,size=30" \
            --message "We had issues updating your device with NinjaOne.\n\nPlease contact Help for assistance." \
            --messagefont "size=14" \
            --icon "https://github.com/distorted-fields/weyland-branding-files/blob/main/random/cloud.png" \
            --button1text "Continue"

        open "$help_link" || true
        exit 1
    fi
}



# Main
# =============================================================
trap cleanup_on_exit EXIT

mdm_server=$(/usr/bin/profiles status -type enrollment 2>/dev/null | /usr/bin/sed -n 's/MDM server: //p' || true)
if [[ "$mdm_server" == *"ninjarmm"* ]]; then
    ninja_set mdmServer "NinjaOne"
    log "INFO: Device already enrolled in NinjaOne, exiting."
    exit 0
fi

# MDM info
profile_dump=$(/usr/bin/profiles -Lv 2>/dev/null || true)
profile_level=$(echo "${profile_dump}" | grep "com.apple.mdm" | awk '{print $1}' || true)
current_mdm_profile_id=$(echo "${profile_dump}" | grep -F "${profile_level} attribute: profileIdentifier: " | awk '{print $4}' || true)
mdm_enrolled_device=$(get_mdm_status)

[ ! -e "$dialog" ] && install_dialog

logging_header

# ADE check
pending_ADE_profile_status=$(/usr/bin/profiles show -type enrollment 2>&1 || true)
log "INFO: ADE status check: ${pending_ADE_profile_status}"
pending_enrollment_url=$(echo "$pending_ADE_profile_status" | grep "ConfigurationURL" | sed -e 's|ConfigurationURL =||g; s|[" ;]||g' || true)

if [[ "$pending_enrollment_url" == *"ninja"* ]]; then
    ade_reenrollment="true"
    log "INFO: Valid NinjaOne ADE re-enrollment found"
else
    ade_reenrollment="false"
    log "INFO: No ADE eligibility, proceeding with Enrollment Profile"
fi

# Initial Prompt
"$dialog" \
    --bannerimage "https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true" \
    --appearance dark \
    --ignorednd \
    --moveable \
    --ontop \
    --big \
    --title "MDM Enrollment Updater" \
    --titlefont "shadow=true,size=30" \
    --icon "https://github.com/distorted-fields/weyland-branding-files/blob/main/random/cloud.png" \
    --message "### **MDM Update Enrollment is a requirement (No Restart Required)**\n\nWe're upgrading how your device is managed to give you a better, more seamless experience. MDM can ensure your device stays up to date, runs optimally, and gets faster support when you need it — all without you having to lift a finger.\n\nJust click Continue and follow the prompts. The whole process takes under 5 minutes and requires no restart.." \
    --messagefont "size=14" \
    --infobuttontext "Help" \
    --infobuttonaction "$help_link" \
    --button1text "Continue"

# Admin check
if /usr/bin/id -Gn "${loggedInUser}" | /usr/bin/grep -q -w admin; then
    log "INFO: ${loggedInUser} is already a local administrator"
else
    log "INFO: ${loggedInUser} is NOT a local administrator, promoting..."
    promote_user_to_admin
fi

unenroll_mdm
reenroll_mdm
validate_reenrollment

exit 0
