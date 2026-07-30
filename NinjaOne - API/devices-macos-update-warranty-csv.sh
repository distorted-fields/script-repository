#!/usr/bin/env bash
# =============================================================
# Purpose: Update NinjaOne warranty information for macOS devices via CSV
#   Expects a CSV of 2 columns - Serial, Warranty End Date in Epoch
# =============================================================
read -p "Enter your NinjaOne ClientID: " ninja_clientID
read -p "Enter your NinjaOne ClientSecret: " ninja_clientSECRET
read -r -p "Drag and drop your CSV: " device_csv


# Functions
# =============================================================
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
function action(){
    device_id=$(curl --silent --location 'https://app.ninjarmm.com/v2/devices-detailed?df=class%3DMAC' \
        -H 'Accept: application/json' \
        -H "Authorization: Bearer $ninja_access_token" | jq --arg serial "$1" '.[] | select(.system.serialNumber == $serial) | .id')

	api_response=$(curl --request PATCH \
		--silent \
		--write-out "\n%{http_code}" \
		--location "https://app.ninjarmm.com//v2/device/$device_id" \
		-H 'Content-Type: application/json' \
		-H "Authorization: Bearer $ninja_access_token" \
		--data "{ \"warranty\": { \"startDate\": null, \"endDate\": $2,  \"manufacturerFulfillmentDate\": null } }"
	)
    echo "$api_response - $1 - $2"
}

# =============================================================
# MAIN 
# =============================================================
generate_ninja_auth
while IFS=, read -r id data; do
    # echo "ID: $id"
    # echo "Epoch: $data"
    action "$id" "$data"
done < "$device_csv"
