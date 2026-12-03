#!/bin/bash

set -euo pipefail

fail() {
  echo "$*" >&2
  exit 1
}

require_tools() {
  for tool in "$@"; do
    command -v "$tool" >/dev/null || fail "Required tool is missing: $tool"
  done
}

connect_cluster() {
  local directory
  directory=$(mktemp -d)
  export KUBECONFIG="${directory}/kubeconfig"
  trap 'rm -f "$KUBECONFIG"; rmdir "$(dirname "$KUBECONFIG")"' EXIT

  az aks get-credentials --subscription "$AKS_SUBSCRIPTION_ID" \
    --resource-group "$AKS_RESOURCE_GROUP" --name "$AKS_CLUSTER_NAME" \
    --file "$KUBECONFIG" --only-show-errors
}

check_cluster() {
  local cluster
  cluster=$(az aks show --subscription "$AKS_SUBSCRIPTION_ID" \
    --resource-group "$AKS_RESOURCE_GROUP" --name "$AKS_CLUSTER_NAME" --output json)

  jq -e '
    .oidcIssuerProfile.enabled == true and
    .securityProfile.workloadIdentity.enabled == true and
    (.oidcIssuerProfile.issuerUrl | type == "string" and startswith("https://"))
  ' <<< "$cluster" >/dev/null ||
    fail "AKS must already have OIDC and workload identity enabled with an HTTPS issuer. Update AKS in its owning repository."
}

load_outputs() {
  local outputs
  [[ "$(terraform workspace show)" == "${TF_VAR_region:?Run this script through Task}" ]] ||
    fail "The selected Terraform workspace does not match the requested region. Run task apply for that region first."

  outputs=$(terraform output -json)
  APIM_NAME=$(read_output APIM_NAME "$outputs")
  SELF_HOSTED_GW_NAME=$(read_output SELF_HOSTED_GW_NAME "$outputs")
  GW_CLIENT_ID=$(read_output SELF_HOSTED_GW_CLIENT_ID "$outputs")
  AZURE_TENANT_ID=$(read_output AZURE_TENANT_ID "$outputs")
  GATEWAY_NAMESPACE=$(read_output GATEWAY_NAMESPACE "$outputs")
  AKS_SUBSCRIPTION_ID=$(read_output AKS_SUBSCRIPTION_ID "$outputs")
  AKS_RESOURCE_GROUP=$(read_output AKS_RESOURCE_GROUP "$outputs")
  AKS_CLUSTER_NAME=$(read_output AKS_CLUSTER_NAME "$outputs")
  SUBSCRIPTION_ID=$(read_output SUBSCRIPTION_ID "$outputs")
  APP_RESOURCE_GROUP=$(read_output APP_RESOURCE_GROUP "$outputs")
  GATEWAY_PROBE_API_ID=$(read_output GATEWAY_PROBE_API_ID "$outputs")
  export APIM_NAME SELF_HOSTED_GW_NAME GW_CLIENT_ID AZURE_TENANT_ID GATEWAY_NAMESPACE
}

read_output() {
  jq -er --arg name "$1" '.[$name].value | strings | select(length > 0)' <<< "$2" ||
    fail "Required Terraform output '$1' is missing. Run task apply for this region before operating the gateway."
}

render() {
  envsubst '${APIM_NAME} ${SELF_HOSTED_GW_NAME} ${GW_CLIENT_ID} ${AZURE_TENANT_ID} ${GATEWAY_NAMESPACE}' \
    < deploy/self-host-gateway.yaml.tmpl
}

action=${1:-}
case "$action" in
  check)
    require_tools terraform az jq kubectl envsubst
    for setting in ARM_SUBSCRIPTION_ID TF_VAR_aks_resource_group TF_VAR_aks_cluster_name; do
      [[ -n "$(printenv "$setting")" ]] || fail "Set ${setting} in .env before running Task. See Readme.md."
    done
    AKS_SUBSCRIPTION_ID="${TF_VAR_aks_subscription_id:-$ARM_SUBSCRIPTION_ID}"
    AKS_RESOURCE_GROUP="$TF_VAR_aks_resource_group"
    AKS_CLUSTER_NAME="$TF_VAR_aks_cluster_name"
    az account show --subscription "$ARM_SUBSCRIPTION_ID" --output none
    check_cluster
    connect_cluster
    kubectl get --raw=/readyz
    printf '\nExisting AKS cluster is ready for the gateway; no cluster settings were changed.\n'
    ;;
  register|deploy|verify|remove|retire-legacy)
    require_tools terraform az jq
    load_outputs
    if [[ "$action" == register ]]; then
      bash ./scripts/create-self-hosted-gateway.sh "$SUBSCRIPTION_ID" \
        "$APP_RESOURCE_GROUP" "$APIM_NAME" "${GW_LOCATION:?Set GW_LOCATION}" \
        "$SELF_HOSTED_GW_NAME" "$GATEWAY_PROBE_API_ID"
      exit
    fi

    require_tools kubectl envsubst
    connect_cluster
    case "$action" in
      deploy)
        check_cluster
        kubectl create namespace "$GATEWAY_NAMESPACE" --dry-run=client -o yaml |
          kubectl apply -f -
        render > deploy/self-host-gateway.yaml
        kubectl apply --dry-run=server --validate=strict -f deploy/self-host-gateway.yaml
        kubectl apply -f deploy/self-host-gateway.yaml
        ;;
      verify)
        kubectl --namespace "$GATEWAY_NAMESPACE" rollout status \
          "deployment/${SELF_HOSTED_GW_NAME}" --timeout=600s
        for ((attempt = 1; attempt <= 60; attempt++)); do
          if response=$(kubectl get --raw="/api/v1/namespaces/${GATEWAY_NAMESPACE}/services/http:${SELF_HOSTED_GW_NAME}-svc:80/proxy/gateway-probe/health") &&
            jq -e --arg gateway "$SELF_HOSTED_GW_NAME" '.gateway == $gateway' <<< "$response" >/dev/null; then
            echo "Gateway is ready and successfully served its APIM configuration probe."
            exit
          fi
          echo "Waiting for gateway configuration and identity propagation (${attempt}/60)..." >&2
          sleep 5
        done
        fail "Gateway probe failed. Check gateway logs, workload identity federation, and APIM configuration API connectivity."
        ;;
      remove)
        render | kubectl delete -f - --ignore-not-found
        rm -f deploy/self-host-gateway.yaml
        ;;
      retire-legacy)
        if [[ "$GATEWAY_NAMESPACE" != default ]]; then
          kubectl --namespace default delete \
            "deployment/${SELF_HOSTED_GW_NAME}" \
            "configmap/${SELF_HOSTED_GW_NAME}-config" \
            "service/${SELF_HOSTED_GW_NAME}-svc" \
            "service/${SELF_HOSTED_GW_NAME}-instance-discovery" --ignore-not-found
        fi
        echo "Legacy default-namespace gateway resources have been retired."
        echo "Legacy Entra application cleanup requires a separately directory-authorized identity; this workflow does not modify app registrations."
        ;;
    esac
    ;;
  *)
    fail "Usage: $0 {check|register|deploy|verify|remove|retire-legacy}"
    ;;
esac
