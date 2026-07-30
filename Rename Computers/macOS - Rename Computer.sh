#!/bin/bash
#                  
#      Purpose: Name a computer based on a string and known variables
#
# =============================================================

# User Account
# =============================================================
USERNAME=""
USERNAME=$(/bin/ls -l /dev/console | /usr/bin/awk '{ print $3 }')
FULLNAME=""
FIRST=""
LAST=""
FULLNAME=$(/Applications/NinjaRMMAgent/programdata/ninjarmm-cli get assignedUserFullName)
if [ -z "$FULLNAME" ]; then
  echo "Assigned user empty, skipping name extaction"
else
  FIRST=$(echo "$FULLNAME" | awk '{print $1}' | sed -e 's/ //g')
  LAST=$(echo "$FULLNAME" | awk '{print $2}')
fi


# Serial Number
# =============================================================
SERIAL=""
SERIAL=$(system_profiler SPHardwareDataType | awk '/Serial/ {print $4}')

# Hardware specs
# =============================================================
if [[ "$(/usr/bin/arch)" == "arm64" ]]; then
    FULLMODEL="$(/usr/libexec/PlistBuddy -c 'print 0:product-name' /dev/stdin <<< "$(/usr/sbin/ioreg -ar -k product-name)")"
    model_screen_size=$(echo "$FULLMODEL" | awk '{print $3}' | sed 's/[-(,)]//g')  #trim any special characters
    model_year=$(echo "$FULLMODEL" | awk '{print $NF}'| sed 's/[-(,)]//g')         #trim any special characters
else
    serial_search_results_json="$(curl -m 10 -sfL "https://km.support.apple.com/kb/index?page=categorydata&serialnumber=${SERIAL}" 2> /dev/null)"
    FULLMODEL="$(osascript -l 'JavaScript' -e 'run = argv => JSON.parse(argv[0]).name.replace(/\s+/g, " ").trim()' -- "${serial_search_results_json}" 2> /dev/null)"
    model_screen_size=$(echo "$FULLMODEL" | awk '{print $3}' | sed 's/[-(,)]//g')  #trim any special characters
    model_year=$(echo "$FULLMODEL" | awk '{print $NF}'| sed 's/[-(,)]//g')         #trim any special characters
fi
MODEL=$(echo "$FULLMODEL" | awk '{print $1$2}')

# Processor
# =============================================================
if [ "$(/usr/bin/arch)" == "arm64" ]; then
    chip=$(system_profiler SPHardwareDataType | grep Chip | sed 's/Chip://g' | sed 's/Apple//g' | sed 's/\ //g')
fi

# Model Year
# =============================================================
# fix naming convention when ports is part of the model name
if [ "$model_year" == "Ports" ] || [ "$model_year" == "ports" ]; then
    model_year=$(echo "$model_full" | cut -d ',' -f2 | sed 's/ //g')
fi
# reduce model year from #### to ##
if [ "$model_year" != "-" ];then 
    trimmed_model_year=$(echo "$model_year" | cut -c 3-4)
fi

# Model Prefix
# =============================================================
# Use if statements to map model names to prefixes
MODEL=""
if [ "$MODEL" == "MacBookPro" ]; then
    model_prefix="MBPro"
elif [ "$MODEL" == "MacBookAir" ]; then
    model_prefix="MBAir"
elif [ "$MODEL" == "MacBook" ]; then
    model_prefix="MacBook"
elif [ "$MODEL" == "MacPro" ]; then
    model_prefix="MacPro"
elif [ "$MODEL" == "iMac" ]; then
    model_prefix="iMac"
elif [ "$MODEL" == "Macmini" ]; then
    model_prefix="MacMini"
else
    echo "Unknown model. Using default prefix."
    model_prefix="Apple"
fi

# =============================================================
# Set computer name
# =============================================================
template="$(/Applications/NinjaRMMAgent/programdata/ninjarmm-cli get machineNamingConvention)"
computerName=$(printf '%s' "$template" \
  | sed -e "s|\$SERIAL|$SERIAL|g" \
        -e "s|\$MODEL|$MODEL|g" \
        -e "s|\$FULLNAME|$FULLNAME|g" \
        -e "s|\$FIRST|$FIRST|g" \
        -e "s|\$LAST|$LAST|g" \
        -e "s|\$USERNAME|$USERNAME|g" \
        -e "s|\$PLATFORM|M|g")
# =============================================================
# Output
# =============================================================
echo "Username: $USERNAME"
echo "Name: $FULLNAME"
echo "First: $FIRST"
echo "Last: $LAST"
echo "Serial Number: $SERIAL"
echo "Full Model: $FULLMODEL"
echo "Model: $MODEL"
echo "Screen Size: $model_screen_size"
echo "Model Year: $model_year"
echo "Setting Computer name to: $computerName"
# =============================================================
if [ "$testRun" == "No" ]; then
  scutil --set HostName "$computerName"
  scutil --set LocalHostName "$computerName"
  scutil --set ComputerName "$computerName"
fi
