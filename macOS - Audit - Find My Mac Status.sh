#!/usr/bin/env bash
# =============================================================
# Purpose: To determine whether Find My Mac has been disabled on Mac.
# Requirements: NinjaOne device custom field - findMyMacStatus
# =============================================================


if [ -e /Library/Preferences/com.apple.FindMyMac.plist ]; then
  fmm_disabled_state=$(defaults read /Library/Preferences/com.apple.FindMyMac.plist FMMEnabled)

  if [  "$fmm_disabled_state" == 1 ]; then
    result="Unlocked"
  else
      if [ -e /Library/Preferences/com.apple.icloud.managed.plist ]; then 
        fmm_disabled_state=$(defaults read /Library/Preferences/com.apple.icloud.managed.plist DisableFMMiCloudSetting)
        if [  "$fmm_disabled_state" == "True" ]; then
          result="Disabled and Locked"
        fi
      else
        result="Unlocked"
      fi
  fi
else
  result="Unlocked"
fi

/Applications/NinjaRMMAgent/programdata/ninjarmm-cli set findMyMacStatus "$result"