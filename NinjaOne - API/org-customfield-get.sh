#!/usr/bin/env bash
# =============================================================
# Purpose: Return the value of an org level custom field across all orgs in a NinjaOne multi-tenant
# =============================================================

read -p "Enter your NinjaOne ClientID: " ninja_clientID
read -p "Enter your NinjaOne ClientSecret: " ninja_clientSECRET
read -p "Enter custom field name: " targeted_field

# =============================================================
# FUNCTIONS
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

function org_action(){
	org=$1
	org_name=$(echo "$org" | cut -d '~' -f1)
  	org_id=$(echo "$org" | cut -d '~' -f2)
  	#-----------------------------------------------------------#
	org_info=$(call_get_api "/v2/organization/$org_id/custom-fields")
	field_status=$(echo "$org_info" | jq -r --arg field "$targeted_field" '.[$field]')
	echo "${org_name}~$org_id~$field_status" >> /tmp/ninja_org_$targeted_field.csv
}


# =============================================================
# MAIN
# =============================================================
generate_ninja_auth

# returns Org Name and ID for all orgs in N1
org_info=$(call_get_api "/v2/organizations" "GET" | jq -r '.[] | [.name, .id] | join("~")' | sed -e 's|"||g')

allowed_subshells=20
while IFS= read -r org
do
	org_action "$org" &
    if (( $(wc -w <<<$(jobs -p)) % $allowed_subshells == 0 )); then wait; fi
done <<< "$org_info"
