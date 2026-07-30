#!/usr/bin/env bash
# =============================================================
# Purpose: Retrieve any NinjaOne issued MDM locks for a macOS serial
# =============================================================

read -p "Enter your NinjaOne ClientID: " ninja_clientID
read -p "Enter your NinjaOne ClientSecret: " ninja_clientSECRET
read -p "Enter a macOS serial: " serial_number

function generate_ninja_auth(){
    auth_response=$(curl --silent --request POST \
        --url https://app.ninjarmm.com/ws/oauth/token \
        --header 'Content-Type: application/x-www-form-urlencoded' \
        --data grant_type=client_credentials \
        --data client_id="$ninja_clientID" \
        --data client_secret="$ninja_clientSECRET" \
        --data scope="monitoring management control")
    ninja_access_token=$(echo "$auth_response" | jq -r '.access_token')
}

generate_ninja_auth

device_id=$(curl --silent --location 'https://app.ninjarmm.com/v2/devices-detailed?df=class%3DMAC' \
        -H 'Accept: application/json' \
        -H "Authorization: Bearer $ninja_access_token" | jq --arg serial "$serial_number" '.[] | select(.system.serialNumber == $serial) | .id')


device_mdm_data=$(curl --silent --location "https://app.ninjarmm.com/v2/device/$device_id/activities?activityType=MDM" \
        -H 'Content-Type: application/json' \
        -H 'Accept: application/json' \
        -H "Authorization: Bearer $ninja_access_token" | jq '[ .activities[] | select(.data.message.params.pin?) | { activityTime: (.activityTime | todate), Event: .data.message.code,
            LockCode: .data.message.params.pin, Issuer: .data.message.params.appUserName } ]')


if [ -z "$device_mdm_data" ]; then
    echo "No MDM lock codes found"
else
    echo "$device_mdm_data"
fi