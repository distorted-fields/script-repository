#!/usr/bin/env bash
# =============================================================
# Purpose: Manage the user access level for all local users based on NinjaOne custom field - respects device to org level inheritance/override
# Requirements: NinjaOne custom fields
#   - userAccessLevel ( Admin / Standard / Blank )
#   - adminAccountName (Local admin account to ignore)
# =============================================================


user_access_level="$(/Applications/NinjaRMMAgent/programdata/ninjarmm-cli get userAccessLevel)"
excluded_admin="$(/Applications/NinjaRMMAgent/programdata/ninjarmm-cli get adminAccountName)"

# Get the current user
currentUser=$(ls -l /dev/console | /usr/bin/awk '{ print $3 }')

function demote_to_std(){
    # set IFS to account for usernames with spaces then unset below
    IFS=$'\n'
    # set the local users into an array
    userList=($(dscl . list /Users | grep -v _))
    unset IFS

    # run loop agains user list array
    for user in "${userList[@]}"
    do
        # check if each user is an admin
        isAdmin=$(dseditgroup -o checkmember -m "${user}" admin | awk '{print $1}')
        echo "$user is admin: $isAdmin"
        
        if [ "$user" != "root" ] && [ "$user" != "daemon" ] && [ "$user" != "nobody" ] && [ "$user" != "" ] && [ "$user" != "$excluded_admin" ]; then
            if [ "$isAdmin" == "yes" ]; then
                echo "$user's permissions being set to STANDARD...."
                sudo dseditgroup -o edit -d "${user}" -t user admin
            else
                echo "$user is already a standard account...."
            fi
        else
            if [ "$user" == "$excluded_admin" ] && [ "$isAdmin" == "no" ]; then
              echo "Granting $excluded_admin admin privileges...."
              # Setting user privileges to admin
              dseditgroup -o edit -a $excluded_admin -t user admin
            else
              echo "Ignoring $user's permissions...."
            fi
        fi
    done

}

function promote_to_admin(){
    # Is current user an admin already?
    isAdmin=$(dseditgroup -o checkmember -m $currentUser admin | awk '{print $1}')
    if [[ $isAdmin == "yes" ]]; then
        echo "The account "${currentUser}" is already an admin, doing nothing..."
    else
        echo "Granting $currentUser admin privileges...."
        # Setting user privileges to admin
        dseditgroup -o edit -a $currentUser -t user admin
    fi
}

# =============================================================
# MAIN
# =============================================================
admin_UUID="$(/Applications/NinjaRMMAgent/programdata/ninjarmm-cli options userAccessLevel | grep "Admin" | awk -F= '{print $1}')"
std_UUID="$(/Applications/NinjaRMMAgent/programdata/ninjarmm-cli options userAccessLevel | grep "Standard" | awk -F= '{print $1}')"
if [ "$user_access_level" == "$admin_UUID" ]; then
    promote_to_admin
elif [ "$user_access_level" == "$std_UUID" ]; then
    demote_to_std
else
    echo "User account is unmanaged, doing nothing"
fi