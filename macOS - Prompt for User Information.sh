#!/usr/bin/env bash
# =============================================================
# Purpose: Use swiftDialog to prompt the user for name/email
# Requirements: NinjaOne device customer fields
#       assignedUserFullName - Line 20
#       assignedUserEmail - Line 23
#
#############################################################
dialog="/usr/local/bin/dialog"
banner_image="https://github.com/distorted-fields/weyland-branding-files/blob/main/wy-banner.png?raw=true"
#-----------------------------------------------------------#
# Update any user information acquired
function update_user_info(){
  user_full_name=$(echo "$user_info" | awk -F 'Name :' '{print $2}' | xargs)
	user_email=$(echo "$user_info" | awk -F 'Email :' '{print $2}' | xargs)

	echo "Updating user info Name: $user_full_name, Email: $user_email"
	# Send information back to NinjaOne
	if [ ! -z "$user_full_name" ]; then 
        /Applications/NinjaRMMAgent/programdata/ninjarmm-cli set assignedUserFullName "$user_full_name"
	fi
	if [ ! -z "$user_email" ]; then
        /Applications/NinjaRMMAgent/programdata/ninjarmm-cli set assignedUserEmail "$user_email"
	fi
}
#-----------------------------------------------------------#
# dialog boxes to present the user
function prompt_both(){
    message="Please enter the **required** information to properly assign your device in our systems."

    $dialog \
        --bannerimage "$banner_image" \
        --appearance dark \
        --blurscreen \
        --height 50% \
        --message "$message" \
        --messagefont "size=14" \
        --textfield "Full Name,value="",prompt=Full Name,required" \
        --textfield "Email,prompt=jdoe@mail.com,required,regex=^[a-zA-Z0-9'.-_+]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)*$,regexerror=Please enter a valid email address." \
        --button1text "Continue"
}
#############################################################
# MAIN
#############################################################
user_info=$(prompt_both)
update_user_info