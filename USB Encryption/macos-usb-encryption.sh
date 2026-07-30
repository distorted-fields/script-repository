#!/bin/bash
# Requires swiftDialog to be installed at /usr/local/bin/dialog - Line 45
# =============================================================
# NinjaOne dropdown variable (Enable/Disable) - requireEncryption or uncomment line below and pass one of the values
# requireEncryption=""
# =============================================================

# Define paths and identifier constants
# =============================================================
SCRIPT_DIR="/usr/local/weylandcorp"
SCRIPT_PATH="${SCRIPT_DIR}/check_usb_for_encryption.sh"
DAEMON_PATH="/Library/LaunchDaemons/com.weylandcorp.forceUsbEncryption.plist"
LABEL="com.weylandcorp.forceUsbEncryption"

# Enable Encryption requirement
# =============================================================
if [ "$requireEncryption" == "Enable" ]; then
    echo "Enabling USB Encryption Requirement..."

    # 1. Ensure directory exists
    mkdir -p "$SCRIPT_DIR"

    # 2. Create the checking script
    cat << 'EOF' > "$SCRIPT_PATH"
#!/bin/bash
MOUNT_DIR="/Volumes"

for volume in "$MOUNT_DIR"/*; do
    if [ -d "$volume" ] && [ "$volume" != "/Volumes/Macintosh HD" ]; then
        VOL_NAME=$(basename "$volume")
        echo "Volume Name: $VOL_NAME"

        PHYSICAL_STORE=$(/usr/sbin/diskutil info "$volume" | awk -F: '/APFS Physical Store/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
        echo "Physical Store: $PHYSICAL_STORE"

        if [ -n "$PHYSICAL_STORE" ]; then
            RAW_DISK=$(/usr/sbin/diskutil info "$PHYSICAL_STORE" | awk -F: '/Part of Whole/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
        else
            RAW_DISK=$(/usr/sbin/diskutil info "$volume" | awk -F: '/Part of Whole/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
        fi
        echo "Raw Disk: $RAW_DISK"

        ENCRYPTION_STATUS=$(diskutil info "$volume" | grep -i "Encrypted:" | awk '{print $NF}')
        echo "Encryption Status: $ENCRYPTION_STATUS"
        
        if [[ "$ENCRYPTION_STATUS" == "None" ]] || [[ "$ENCRYPTION_STATUS" == "No" ]]; then           
            # Prompt user for password using swiftDialog secure input field
            DIALOG_OUT=$(/usr/local/bin/dialog \
                --bannerimage "https://github.com/weylandcorp-MSP/branding-files/blob/main/weylandcorp-Banner.png?raw=true" \
                --appearance dark \
                --big \
                --moveable true \
                --ontop \
                --title "Data Security | Unencrypted USB" \
                --message "The external drive **${VOL_NAME}** is unencrypted. To use this drive, it must be erased and encrypted.\n\n**WARNING: **Encrypting will erase all existing data on this drive.\n\nEnter a password below to format it as **APFS (Encrypted)**, or click **Eject**." \
                --icon "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/FileVaultIcon.icns" \
                --textfield "Encryption Password",secure,required \
                --button1text "Encrypt & Erase" \
                --button2text "Eject Drive" \
                --json)
            RESPONSE=$?

            
            if [ "$RESPONSE" -eq 0 ]; then
                # Extract entered password from swiftDialog JSON output
                PASS=$(echo "$DIALOG_OUT" |  grep "Encryption Password" | awk '{print $NF}' | tr -d '"')
                
                if [ -n "$PASS" ] && [ -n "$RAW_DISK" ]; then
                    # Unmount and format the drive as APFS Encrypted using diskutil
                    /usr/sbin/diskutil eraseDisk APFS "$VOL_NAME" GPT "$RAW_DISK"

                    if [ -n "$VOL_NAME" ]; then
                        echo "Encrypting with password: $PASS"
                        echo "$PASS" | /usr/sbin/diskutil apfs encryptVolume "$VOL_NAME" -user disk -stdinpassphrase
                        /usr/sbin/diskutil eject "$RAW_DISK"
                    fi
                else
                    diskutil eject "$volume"
                fi
            else
                # User clicked Eject or closed dialog
                diskutil eject "$volume"
            fi
        fi
    fi
done
EOF

    # 3. Set script permissions
    chmod +x "$SCRIPT_PATH"

    # 4. Create LaunchDaemon Plist
    cat << EOF > "$DAEMON_PATH"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>${SCRIPT_PATH}</string>
    </array>
    <key>WatchPaths</key>
    <array>
        <string>/Volumes</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
</dict>
</plist>
EOF

    # 5. Set owner & permissions for LaunchDaemon
    chown root:wheel "$DAEMON_PATH"
    chmod 644 "$DAEMON_PATH"

    # 6. Load the LaunchDaemon
    launchctl bootout system "$DAEMON_PATH" 2>/dev/null
    launchctl bootstrap system "$DAEMON_PATH"

    echo "SUCCESS: USB Encryption Enforcement successfully enabled."

# Disable Encryption Requirement
# =============================================================
elif [ "$requireEncryption" == "Disable" ]; then
    echo "Disabling USB Encryption Requirement & Cleaning Up..."

    # 1. Unload LaunchDaemon if running
    launchctl bootout system "$DAEMON_PATH" 2>/dev/null
    
    # 2. Remove files
    [ -f "$DAEMON_PATH" ] && rm -f "$DAEMON_PATH"
    [ -f "$SCRIPT_PATH" ] && rm -f "$SCRIPT_PATH"

    echo "SUCCESS: USB Encryption Enforcement successfully removed."

else
    echo "ERROR: Invalid value received for requireEncryption: '$requireEncryption'. Expected 'Enable' or 'Disable'."
    exit 1
fi