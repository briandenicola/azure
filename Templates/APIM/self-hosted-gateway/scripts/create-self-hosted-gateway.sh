#!/bin/bash

set -euo pipefail

if [[ $# -ne 6 ]]; then
  echo "Usage: $0 SUBSCRIPTION_ID RESOURCE_GROUP APIM_NAME LOCATION GATEWAY_NAME PROBE_API_ID" >&2
  exit 1
fi

SUBSCRIPTION_ID=$1
RG=$2
APIM_NAME=$3
GW_LOCATION=$4
GW_NAME=$5
PROBE_API_ID=$6

BASE_URI="/subscriptions/${SUBSCRIPTION_ID}/resourceGroups/${RG}/providers/Microsoft.ApiManagement/service/${APIM_NAME}/gateways/${GW_NAME}"
API_VERSION="2024-05-01"

BODY=$(jq -n --arg location "$GW_LOCATION" \
  '{properties: {locationData: {name: $location}, description: "Self-hosted gateway"}}')

echo "Registering self-hosted gateway for ${APIM_NAME}..."
az rest --method put --uri "${BASE_URI}?api-version=${API_VERSION}" --body "$BODY" --output none
az rest --method put --uri "${BASE_URI}/apis/${PROBE_API_ID##*/}?api-version=${API_VERSION}" --output none