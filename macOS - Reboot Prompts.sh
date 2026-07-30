#!/usr/bin/env bash
# =============================================================
# Purpose: Prompt the user to reboot, showing increasingly urgent messages based on days since reboot
# Requirements: swiftDialog
# =============================================================
dialog="/usr/local/bin/dialog"
banner="https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true"

# =============================================================
minimumPromptValue="7" # Minimum uptime before prompts begin
maximumPromptValue="30" # Max uptime before user is required to reboot
middlePromptValue=$(( (minimumPromptValue + maximumPromptValue) / 2 ))
# =============================================================


function deferrable_prompt(){
    message="Your device hasn't been restarted in $daysValue days. To ensure you receive the latest security updates and maintain performance, company policy requires a reboot every $maximumPromptValue days.\n\nPlease save your work and select Reboot Now, or click Later to restart at a more convenient time today."
    if [[ $daysValue -le $middlePromptValue ]]; then
        # Low Urgency (Green)
        ICON="SF=clock.arrow.trianglehead.clockwise.rotate.90.path.dotted,colour=#4CAF50"
    
    elif [[ $daysValue -lt $maximumPromptValue ]]; then
        # Medium Urgency (Orange)
        ICON="SF=clock.arrow.trianglehead.clockwise.rotate.90.path.dotted,colour=#FF9800"
    else
        # High Urgency (Red)
        ICON="SF=clock.badge.exclamationmark,colour=#F44336"
    fi
    
    $dialog \
        --bannerimage "$banner" \
        --appearance dark \
        --ontop \
        --big \
        --moveable true \
        --icon "$ICON" \
        --title "System Restart Recommended" \
        --titlefont "shadow=true,size=30,colour=#FFFDF4" \
        --message "$message" \
        --messagefont "size=18" \
        --button1text "Reboot Now" \
        --button2text "Later"
    
    case $? in
        0)
            echo "Pressed Reboot Now Button"
           sudo shutdown -r now
            ;;
        2)
            echo "Pressed Later Button"
            exit 0
            ;;
        *)
            echo "Something else happened"
            exit 0
            ;;
        esac

}

function reboot_prompt(){
    message="To maintain security compliance, your device must restart now as it has exceeded the $maximumPromptValue-day limit.\n\nPlease save your files immediately. You can click Reboot Now to start right away, otherwise, the system will restart automatically when the timer expires."
    $dialog \
        --bannerimage "$banner" \
        --appearance dark \
        --ontop \
        --big \
        --moveable true \
        --icon "SF=clock.badge.exclamationmark,colour=#F44336"  \
        --title "Action Required: Automatic Reboot in 5 Minutes" \
        --titlefont "shadow=true,size=30,colour=#FFFDF4" \
        --message "$message" \
        --messagefont "size=18" \
        --button1text "Reboot Now" \
        --timer 300
    
    case $? in
        0)
            echo "Pressed Reboot Now Button"
            sudo shutdown -r now
            ;;
        *)
            echo "Something else happened....like a timeout"
            sleep 5 
            sudo shutdown -r now
            ;;
        esac

}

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

# Prompt logic
# =============================================================
if [[ $daysValue -ge $minimumPromptValue ]]; then
    if [[ $daysValue -ge $maximumPromptValue ]]; then
        if [[ "$forceReboot" == "Yes" ]]; then
            echo "Device uptime max met, show non-deferrable prompt"
            reboot_prompt
        else
            echo "Device uptime max met, but force reboot is set to no"
            deferrable_prompt
        fi
    else
        echo "Device uptime minimum met, but not maximum, show deferrable prompt"
        deferrable_prompt
    fi
else
    echo "Device uptime minimum not met, skipping prompt"
fi