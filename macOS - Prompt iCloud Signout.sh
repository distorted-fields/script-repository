#!/usr/bin/env bash
# =============================================================
# Purpose: Prompt User to sign out of iCloud
#   Useful with a process that detects iCloud accounts then restricts iCloud sign-in via MDM once signed out
# =============================================================
dialog="/usr/local/bin/dialog"


$dialog \
    --bannerimage "https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true" \
    --appearance dark \
    --ontop \
    --icon "/System/Library/CoreServices/iCloud+.app/Contents/Resources/AppIcon.icns" \
    --title "iCloud Account Management" \
    --titlefont "shadow=true,size=30,colour=#FFFDF4" \
    --message "It looks like your computer is currently signed in to iCloud, but please note that your organization has chosen to restrict or disable iCloud functionality for security and compliance reasons.\n\nPlease click OK to be redirected to System Preferences -> AppleID. Scroll down and click on 'Sign Out'" \
    --messagefont "size=14" \
    --button1text "Ok"

open /System/Library/PreferencePanes/AppleIDPrefPane.prefPane