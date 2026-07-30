#!/usr/bin/env bash
# =============================================================
# Purpose: Update a NinjaOne device Custom Field on a CSV of Device Serials
# =============================================================

read -p "Enter your NinjaOne ClientID: " ninja_clientID
read -p "Enter your NinjaOne ClientSecret: " ninja_clientSECRET
read -p "Enter your target Custom Field Name: " custom_field_name
read -p "Enter your target Custom Field value: " custom_field_value
read -r -p "Drag and drop your target serial CSV: " device_csv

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

function call_get_api(){
	endpoint=$1
	action="GET"
	api_response=$(curl --request $action \
		--write-out "%{http_code}" \
		--silent \
	  	--url "https://app.ninjarmm.com$endpoint" \
	  	-H "Accept: application/json" \
	  	-H "Authorization: Bearer $ninja_access_token"
	)
	responseStatus=${api_response: -3}
	api_response=${api_response%???}
	echo $api_response
}

function action(){
	device_id=$(curl --silent --location 'https://app.ninjarmm.com/v2/devices-detailed?df=class%3DMAC' \
        -H 'Accept: application/json' \
        -H "Authorization: Bearer $ninja_access_token" | jq --arg serial "$1" '.[] | select(.system.serialNumber == $serial) | .id')

	api_response=$(curl --request PATCH \
		--silent \
		--write-out "\n%{http_code}" \
		--location "https://app.ninjarmm.com//v2/device/$device_id/custom-fields" \
		-H 'Content-Type: application/json' \
		-H "Authorization: Bearer $ninja_access_token" \
		--data "$(jq -n --arg field "$custom_field_name" --arg value "$custom_field_value" '{($field): $value}')"
	)
    echo "$api_response - $1"
}

# =============================================================
# MAIN 
# =============================================================
generate_ninja_auth

allowed_subshells=20
while IFS= read -r device
do
	action "$device"
    if (( $(wc -w <<<$(jobs -p)) % $allowed_subshells == 0 )); then wait; fi  
done <<< "$device_ids"