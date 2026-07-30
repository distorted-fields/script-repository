#!/usr/bin/env bash
# =============================================================
# Purpose: Checks if user has Find My Mac enabled, prompts them to disable
#   Could be set up on a loop to continous prompt until user disables FMM
# Requirements: NinjaOne device custom field for reporting back - findMyMacStatus - Line 97
# =============================================================
dialog="/usr/local/bin/dialog"
curl -sL "https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true" -o /tmp/banner.png

# Disable FMM message
# =============================================================
message="Your computer is reporting Find My Mac is enabled.
This poses a security risk for your organization.

Please click OK to be redirected to System Settings -> AppleID -> Saved to iCloud. Click on 'See all' then locate and click 'Find My Mac'. Afterward, click 'Turn Off' and follow the on-screen prompts to disable Find My."


# Functions
# =============================================================
function prompt_user() {
    $dialog \
        --bannerimage "/tmp/banner.png" \
        --appearance dark \
        --ontop \
        --icon "/System/Library/CoreServices/iCloud+.app/Contents/Resources/AppIcon.icns" \
        --title "iCloud Account Management" \
        --titlefont "shadow=true,size=30,colour=#FFFDF4" \
        --message "$message" \
        --messagefont "size=14" \
        --button1text "Ok"
}

function CheckWOL() {
    wol_setting=$(systemsetup -getwakeonnetworkaccess | awk '{print $NF}')

    if [[ "$wol_setting" == "Off" ]]; then
        echo "WoL is off. Turning On"
        pmset womp 1 > /dev/null 2>&1
        wol_setting=$(systemsetup -getwakeonnetworkaccess | awk '{print $NF}')  # Update wol_setting
        echo "WoL is $wol_setting"
    else
        echo "WoL is on. Do nothing..."
    fi
}

function CheckLocationServices(){
    LocationService=$(defaults read /var/db/locationd/Library/Preferences/ByHost/com.apple.locationd.plist LocationServicesEnabled)

    if [[ "$LocationService" == "0" ]]; then
        echo "LocationService is off. Turning On"
        /usr/bin/defaults write /var/db/locationd/Library/Preferences/ByHost/com.apple.locationd LocationServicesEnabled -bool true; /bin/launchctl kickstart -k system/com.apple.locationd       
        LocationService=$(defaults read /var/db/locationd/Library/Preferences/ByHost/com.apple.locationd.plist LocationServicesEnabled)
        echo "Location Service is $LocationService"
    else
        echo "LocationService is on. Do nothing..."
    fi
}

# Audit FMM status
# =============================================================
fmmState=$(defaults read /Library/Preferences/com.apple.FindMyMac.plist FMMEnabled)
if [[ "$fmmState" == "1" ]]; then
    echo "Find My Mac is enabled, prompt user"
    prompt_user
    CheckWOL
    CheckLocationServices  
    open "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane?iCloud" 
    sleep 60
    fmmState=$(defaults read /Library/Preferences/com.apple.FindMyMac.plist FMMEnabled)
fi

# Prompt user
# =============================================================
if [[ "$fmmState" == "1" ]]; then 
    echo "User did not disable Find My Mac"
else  
    echo "Find My Mac not enabled. Locking option to enable in System Preferences...."
    if [ -f "/Library/Preferences/com.apple.icloud.managed.plist" ]; then
        defaults write /Library/Preferences/com.apple.icloud.managed.plist DisableFMMiCloudSetting True
    else
        touch /Library/Preferences/com.apple.icloud.managed.plist
        # check to ensure the file was created successfully
        if [ $? -eq 0 ]; then
            echo "File icloud.managed.plist created successfully."
            defaults write /Library/Preferences/com.apple.icloud.managed.plist DisableFMMiCloudSetting True
        else
            echo "Error: File icloud.managed.plist creation failed."
            exit 1
        fi
    fi
fi

# Final Check
# =============================================================
finalCheck=$(defaults read /Library/Preferences/com.apple.icloud.managed.plist DisableFMMiCloudSetting)
if [  "$finalCheck" == "True" ]; then
    /Applications/NinjaRMMAgent/programdata/ninjarmm-cli set findMyMacStatus "Disabled and Locked"
fi