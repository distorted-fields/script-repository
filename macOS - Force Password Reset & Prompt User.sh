#!/usr/bin/env bash
# =============================================================
# Purpose: Prompt user to change their password via logout
# Requirements: swiftDialog
# =============================================================
dialog="/usr/local/bin/dialog"
currentUser=$(/bin/ls -l /dev/console | /usr/bin/awk '{ print $3 }')

# Configurable Variables
# =============================================================
company_admin="" # if this user is logged in, do not change their password

# Dialog Prompt
# =============================================================
dialogTitle="weylandcorp | User Password Reset"
dialogIcon="/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/FileVaultIcon.icns"
dialogBanner="https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true"
dialogMessage="As required by your organization, the password for $currentUser must now be changed.\n\nPlease logout and log back in to be prompted to change your password."


# Run only if a user is logged in and not the admin account
# =============================================================
if [ "$currentUser" != "root" ] && [ "$currentUser" != "$company_admin" ]; then
    echo "$currentUser is logged in..."

    "$dialog" \
        --bannerimage "$dialogBanner" \
        --bannerheight 100 \
        --title "$dialogTitle" \
        --titlefont "shadow=true,size=20" \
        --message "$NinjaOneHeading" \
        --messagefont "size=14" \
        --infotext "$dialogMessage" \
        --icon "$dialogIcon" \
        --iconsize 100 \
        --messagealignment center \
        --infotextalignment center \
        --button1text "Log out now" \
        --button2text "Later"

    UserResponse=$?

    if [[ "$UserResponse" == "0" ]]; then
        echo "User clicked log out..."
        # Require password reset on next login
        /usr/bin/pwpolicy -u "$currentUser" -setpolicy "newPasswordRequired=1"
        /bin/launchctl bootout gui/$(id -u "$currentUser")
    else
        echo "User postponed logout."
    fi
else
    echo "$currentUser is an admin or root. Skipping password reset."
    exit 0
fi
