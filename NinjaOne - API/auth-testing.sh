#!/usr/bin/env bash
# =============================================================
# Purpose: NinjaOne Auth Checker
# =============================================================

read -p "Enter your NinjaOne ClientID: " ninja_clientID
read -p "Enter your NinjaOne ClientSecret: " ninja_clientSECRET
read -p "Enter custom Redirct URI: " redirect_uri



# List of available scopes
# =============================================================
AVAILABLE_SCOPES=("monitoring" "management" "control" "offline_access")
SELECTED_SCOPES=()

echo ""
echo "--- Select your scopes (y/n) ---"

for scope in "${AVAILABLE_SCOPES[@]}"; do
    read -p "Include '$scope'? [y/n]: " choice
    
    # Convert input to lowercase to handle Y/y
    case "$choice" in
        y|Y)
            SELECTED_SCOPES+=("$scope")
            ;;
        *)
            continue
            ;;
    esac
done

# Join the array into a space-separated string
SCOPES=$(IFS=' '; echo "${SELECTED_SCOPES[*]}")
# =============================================================
function generate_cc_ninja_auth(){
  echo ""
  echo "── Client Credentials flow ──────────────────────────────────"
  echo "Client ID     : $ninja_clientID"
  echo "Client Secret : $ninja_clientSECRET"
  echo "Scopes        : $SCOPES"
  echo "Redirect URI  : $redirect_uri"
  echo "Response : "

  auth_response=$(curl --silent --request POST \
    --url https://app.ninjarmm.com/ws/oauth/token \
    --header 'Content-Type: application/x-www-form-urlencoded' \
    --data grant_type=client_credentials \
    --data client_id="$ninja_clientID" \
    --data client_secret="$ninja_clientSECRET" \
    --data scope="$SCOPES")
  ninja_access_token=$(echo "$auth_response" | jq -r '.access_token')
  echo "$auth_response" | jq -r '.'
}


function generate_oauth_ninja_auth(){
  URL_ENCODED_SCOPES="${SCOPES// /%20}"
  URL="https://app.ninjarmm.com/ws/oauth/authorize?response_type=code&client_id=$ninja_clientID&redirect_uri=$redirect_uri&scope=$URL_ENCODED_SCOPES"
  open $URL
  #-----------------------------------------------------------#
  echo "Paste the code value from that URL here: "
  read -r AUTH_CODE
  extracted_code=$(echo "$AUTH_CODE" | sed 's/.*code=//;s/&.*//')
  
  echo ""
  echo "── Authorization Code flow ──────────────────────────────────"
  echo "Client ID     : $ninja_clientID"
  echo "Client Secret : $ninja_clientSECRET"
  echo "Scopes        : $SCOPES"
  echo "Redirect URI  : $redirect_uri"
  echo "Auth Code     : $extracted_code"
  echo "Response : "

  # run this to get the refresh token
  auth_response=$(curl --silent --request POST \
    --url https://app.ninjarmm.com/ws/oauth/token \
    --header 'Content-Type: application/x-www-form-urlencoded' \
    --data grant_type=authorization_code \
    --data client_id=$ninja_clientID \
    --data client_secret=$ninja_clientSECRET \
    --data code="$extracted_code" \
    --data redirect_uri=$redirect_uri)
  refresh_token=$(echo "$auth_response" | jq -r '.refresh_token')
  echo "$auth_response" | jq -r '.'

  #-----------------------------------------------------------#
  if [[ "$SCOPES" == *"offline_access"* ]]; then
    echo ""
    echo "── Refresh Token ──────────────────────────────────"
    auth_response=$(curl --request POST \
      --url https://app.ninjarmm.com/ws/oauth/token \
      --header 'Content-Type: application/x-www-form-urlencoded' \
      --data grant_type=refresh_token \
      --data client_id=$ninja_clientID \
      --data client_secret=$ninja_clientSECRET \
      --data refresh_token=$refresh_token)
    echo "$auth_response" | jq -r '.'
  fi
}

# =============================================================
# MAIN
# =============================================================
echo "Which auth method would you like to Test:"

# Define the options
options=("OAuth" "Client Credentials")

# Create the menu
select opt in "${options[@]}"; do
    case $opt in
        "OAuth")
            generate_oauth_ninja_auth
            break
            ;;
        "Client Credentials")
            generate_cc_ninja_auth
            break
            ;;
        *)
            echo "Invalid option. Please choose 1 or 2."
            ;;
    esac
done