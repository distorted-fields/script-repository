#!/usr/bin/env bash
# =============================================================
# Purpose: Audit the logged in iCloud account
# Requirements: NinjaOne device custom field - icloudAccount
# =============================================================


loggedInUser=$(stat -f%Su /dev/console)
icloudaccount=$( defaults read /Users/$loggedInUser/Library/Preferences/MobileMeAccounts.plist Accounts | grep AccountID | cut -d '"' -f 2)
if [ -z "$icloudaccount" ]; then
    result="No Accounts Signed In"
else
    result="$icloudaccount"
fi

/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set icloudAccount $result