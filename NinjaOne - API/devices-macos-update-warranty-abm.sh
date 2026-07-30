#!/usr/bin/env bash
# =============================================================
# Purpose: Sync Apple Business Manager devices warranty data to NinjaOne
# =============================================================

read -p "Please enter your NinjaOne ClientID: " ninja_clientID
read -p "Please enter your NinjaOne ClientSecret: " ninja_clientSECRET
read -p "Drag/Drop your .pem file you downloaded from Apple: " PRIVATE_KEY_FILE
read -p "Enter the Apple Business Manager Client ID: " CLIENT_ID
read -p "Enter the Apple Business Manager Key ID: " KEY_ID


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

function gen_abm_auth(){
    ASSERTION=$(python3 - "$PRIVATE_KEY_FILE" "$CLIENT_ID" "$KEY_ID" <<'EOF'
import os
import datetime as dt
import uuid as uuid
import argparse
from authlib.jose import jwt
from Crypto.PublicKey import ECC

def main():
    parser = argparse.ArgumentParser(description="Generate a client assertion for Apple Business or School Manager API.  Arguments should be enclosed in quotation marks for this script (e.g. \"/path/to/file\")")
    parser.add_argument("private_key_file_path", help="Path to the private key file (.pem)")
    parser.add_argument("client_id", help="Client ID")
    parser.add_argument("key_id", help="Key ID")
    args = parser.parse_args()

    private_key_file = args.private_key_file_path
    client_id = args.client_id
    key_id = args.key_id
    team_id = args.client_id 
    audience = "https://account.apple.com/auth/oauth2/v2/token"
    alg = "ES256"
    
    # Define the issue timestamp.
    issued_at_timestamp = int(dt.datetime.utcnow().timestamp())
    
    # Define the expiration timestamp, which may not exceed 180 days from the issue timestamp.
    expiration_timestamp = issued_at_timestamp + 86400*180

    # Convert expiration_timestamp to Gregorian time (datetime object)
    expiration_datetime = dt.datetime.utcfromtimestamp(expiration_timestamp)

    # Format the datetime object as a string (e.g., "YYYY-MM-DD HH:MM:SS")
    expiration_gregorian = expiration_datetime.strftime("%Y-%m-%d_%H.%M.%S")

    # Define the JWT headers.
    headers = dict()
    headers['alg'] = alg
    headers['kid'] = key_id
    
    # Define the JWT payload.
    payload = dict()
    payload['sub'] = client_id
    payload['aud'] = audience
    payload['iat'] = issued_at_timestamp
    payload['exp'] = expiration_timestamp
    payload['jti'] = str(uuid.uuid4())
    payload['iss'] = team_id

    # Open the private key.
    try:
        with open(private_key_file, 'rt') as file:
            private_key = ECC.import_key(file.read())
    except FileNotFoundError:
        print(f"Error: Private key file not found at {private_key_file}")
        return  # Exit the script

    # Encode the JWT and sign it with the private key.
    try:
        client_assertion = jwt.encode(header=headers,payload=payload,key=private_key.export_key(format='PEM')).decode('UTF-8')
    except Exception as e:
        print(f"Error encoding JWT: {e}")
        return

    print(client_assertion)

if __name__ == "__main__":
    main()

EOF
    )

    abm_access_token=$(curl -s -X POST "https://account.apple.com/auth/oauth2/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "grant_type=client_credentials" \
        -d "client_id=$CLIENT_ID" \
        -d "client_assertion_type=urn:ietf:params:oauth:client-assertion-type:jwt-bearer" \
        -d "client_assertion=$ASSERTION" \
        -d "scope=business.api" | jq -r '.access_token')
}

function get_warranty_info(){
    device_serials=$(curl --silent --location --globoff 'https://api-business.apple.com/v1/orgDevices?limit=1000&fields[orgDevices]=serialNumber' \
        --header "Authorization: Bearer $abm_access_token" \
        | jq -r '.data[] | [.id] | @csv' | sed -e 's|"||g')

    while IFS= read -r current_serial
    do
        echo "Current: $current_serial"
        warranty_data=$(curl --silent --location "https://api-business.apple.com/v1/orgDevices/$current_serial/appleCareCoverage" \
            --header "Authorization: Bearer $abm_access_token" \
            | jq -r '.data[0].attributes | [.startDateTime, .endDateTime] | @csv' | sed -e 's|"||g')
        if [ "$warranty_data" == "," ]; then
            echo "  Error: $current_serial did not return warranty"
        else
            echo "  Warranty: $warranty_data"
            update_ninja_warranty "$current_serial" "$warranty_data"
        fi
    done <<< "$device_serials"
}

function update_ninja_warranty(){
    target_serial="$1"
    current_warranty="$2"
    #-----------------------------------------------------------#
    start=$(echo "$current_warranty" | cut -d, -f1 )
    start_epoch=$(date -j -f "%Y-%m-%dT%H:%M:%SZ" "$start" "+%s")
    
    end=$(echo "$current_warranty" | cut -d, -f2)
    end_epoch=$(date -j -f "%Y-%m-%dT%H:%M:%SZ" "$end" "+%s")
    #-----------------------------------------------------------#
    current_device_id=$(echo "$ninja_devices" | jq --arg sn "$target_serial" '.[] | select(.system.serialNumber == $sn) | .id')
    
    if [ -z "$current_device_id" ]; then
        echo "  Error: $target_serial not found in NinjaOne"
        return 1 
    fi
    #-----------------------------------------------------------#
    echo "  Updating..."
    api_response=$(curl --request PATCH \
		--silent \
		--write-out "\n%{http_code}" \
		--location "https://app.ninjarmm.com/v2/device/$current_device_id" \
		-H 'Content-Type: application/json' \
		-H "Authorization: Bearer $ninja_access_token" \
		--data "{ \"warranty\": { \"startDate\": $start_epoch, \"endDate\": $end_epoch} }"
	)
    http_status=$(echo "$api_response" | tail -n1)

    if [ "$http_status" -eq 200 ] || [ "$http_status" -eq 204 ]; then
        echo "  Success."
    else
        echo "  Update failed with status: $http_status"
        echo "  $api_response" | sed '$d' 
    fi
}

#############################################################
# MAIN
#############################################################
generate_ninja_auth
#-----------------------------------------------------------#
ninja_devices=$(curl --silent --location 'https://app.ninjarmm.com/v2/devices-detailed' \
    -H 'Content-Type: application/json' \
	-H "Authorization: Bearer $ninja_access_token")
#-----------------------------------------------------------#
gen_abm_auth
get_warranty_info