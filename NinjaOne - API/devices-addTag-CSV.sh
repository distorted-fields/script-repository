#!/usr/bin/env bash
# =============================================================
# Purpose: Tag all devices in a CSV by name or serial - pulls a list of NinjaOne tags available
# =============================================================

read -p "Enter your NinjaOne ClientID: " ninja_clientID
read -p "Enter your NinjaOne ClientSecret: " ninja_clientSECRET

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
echo ""
echo "Available Tags:"

curl -s --location 'https://app.ninjarmm.com/v2/tag' \
     -H "Authorization: Bearer $ninja_access_token" | \
     jq -r '.tags[] | "\(.id)\t\(.name)"' | column -s $'\t' -t


# --- Input Section ---
read -p "Enter the NinjaOne Organization ID: " org_id
read -p "Enter the path to your CSV file: " csv_file
echo ""

while true; do
    read -p "Does the CSV contain device names or serial numbers? [names/serials]: " csv_identifier_type
    case "$csv_identifier_type" in
        names|name|n|N)
            csv_identifier_type="names"
            break
            ;;
        serials|serial|s|S)
            csv_identifier_type="serials"
            break
            ;;
        *)
            echo "Please enter 'names' or 'serials'."
            ;;
    esac
done

read -p "Enter a tag ID to be used: " tagID

if [[ ! -f "$csv_file" ]]; then
    echo "Error: File $csv_file not found."
    exit 1
fi

# --- Step 1: Pre-fetch the Org Devices ---
echo "Fetching device list for Org $org_id..."
org_devices_json=$(curl -s -X GET "https://api.ninjarmm.com/v2/devices-detailed?df=org=$org_id" \
    -H "Authorization: Bearer $ninja_access_token" \
    -H "Accept: application/json")

# --- Step 2: Collect all matching IDs into an array ---
all_found_ids=()

while IFS=, read -r csv_identifier || [ -n "$csv_identifier" ]; do
    # Cleanup input (remove carriage returns and extra spaces)
    identifier_clean=$(echo "$csv_identifier" | tr -d '\r' | xargs)
    if [[ -z "$identifier_clean" ]]; then continue; fi

    # Search the local JSON for the ID
    if [[ "$csv_identifier_type" == "serials" ]]; then
        ids=$(echo "$org_devices_json" | jq -r --arg serial_number "$identifier_clean" '.[] | select((.system.serialNumber // "") == $serial_number) | .id')
    else
        ids=$(echo "$org_devices_json" | jq -r --arg device_name "$identifier_clean" '.[] | select(.systemName == $device_name or .displayName == $device_name) | .id')
    fi
    
    if [[ -n "$ids" && "$ids" != "null" ]]; then
        for id in $ids; do
            all_found_ids+=("$id")
            echo "[+] Matched: $identifier_clean (ID: $id)"
        done
    else
        echo "[-] Not found: $identifier_clean"
    fi
done < "$csv_file"

# --- Step 3: Perform the Bulk Tagging ---
if [ ${#all_found_ids[@]} -eq 0 ]; then
    echo "No matching devices found to tag. Exiting."
    exit 0
fi

# Convert the Bash array to a JSON array format [123,456,789]
json_array=$(printf '%s\n' "${all_found_ids[@]}" | jq -R . | jq -s -c .)

echo "Sending bulk tag request for ${#all_found_ids[@]} devices..."

curl --location "https://api.ninjarmm.com/v2/tag/device" \
--header 'Content-Type: application/json' \
--header "Authorization: Bearer $ninja_access_token" \
--data "{
    \"assetIds\": $json_array,
    \"tagIdsToAdd\": [$tagID]
}"

echo "\nProcess complete."
