# APIM self-hosted gateway on existing AKS

This example provisions **classic Developer-tier Azure API Management** and runs
its self-hosted gateway on an **existing AKS cluster**, using Microsoft Entra
workload identity instead of client secrets.

The APIM service tier and gateway container version are different things:
`Developer_1` is a classic APIM tier; the gateway image is pinned to
`mcr.microsoft.com/azure-api-management/gateway:2.13.2`, the latest stable gateway
release checked on December 3, 2026. APIM v2 service tiers currently do not support
self-hosted gateways.

## Architecture

![Azure resources](./assets/public.png)

Terraform creates APIM, its VNet and supporting subnets, a static public IP,
managed identities, custom configuration-API roles, and a separate monitoring
resource group containing Log Analytics and Application Insights.

It reads the existing AKS cluster's OIDC and workload-identity settings using an
AzAPI **data source**. It does not create, update, upgrade, or destroy AKS, its
node resource group, or its infrastructure.

APIM adds a service-owned `FirstPartyUsage` IP tag to its public IP after
attachment. Terraform ignores changes to that specific tag so later applies do
not attempt to replace the in-use address.

Terraform creates a dedicated user-assigned managed identity for the gateway
through Azure Resource Manager. Its federated credential trusts:

```text
issuer:   existing AKS OIDC issuer URL
subject:  system:serviceaccount:<gateway-namespace>:<gateway-name>
audience: api://AzureADTokenExchange
```

The Kubernetes service account references the managed identity's client ID and tenant.
The workload-identity webhook injects a projected token into the gateway pod,
which uses `config.service.auth: workloadIdentity` to retrieve its configuration.
No app registration, application password, gateway access token, or Kubernetes
Secret is created. The deployment does not require Microsoft Graph application
creation permissions.

APIM's system-assigned identity has the configuration access-validator role at
resource-group scope. The gateway's managed identity has the configuration-reader
role at APIM scope.

A LoadBalancer Service exposes HTTP/HTTPS; a headless UDP Service supports gateway
instance discovery. A small, subscription-free `GET /gateway-probe/health` API
returns the gateway name from an APIM policy. It has no backend and exists to
verify that the self-hosted gateway successfully retrieved and served its APIM
configuration.

## Prerequisites

- An Azure subscription with permission to provision APIM and monitoring, create
  user-assigned managed identities and federated credentials, create custom roles,
  and assign those roles.
- An existing AKS cluster with **OIDC issuer and workload identity already
  enabled**, managed in its own repository. The AKS subscription may differ from
  the APIM subscription; this example uses the APIM tenant's Azure authentication
  for its Terraform resource reads.
- Permission to read AKS metadata, obtain user kubeconfig credentials, create the
  gateway namespace, manage its Kubernetes resources, and use the Kubernetes
  `services/proxy` API for verification.
- Network access from your machine to the AKS API server. Gateway pods need HTTPS
  access to APIM's configuration endpoint and Microsoft Entra endpoints.
- Go Task, Terraform >= 1.4, Azure CLI, Bash, jq, envsubst, and kubectl. Entra-enabled
  AKS clusters may also require kubelogin.

Sign into Azure before running Task. Each cluster operation obtains credentials
for the explicitly configured cluster in a temporary kubeconfig and removes it
afterward; your normal kubeconfig and current context are not changed.

## Configuration

Task automatically loads the local, gitignored `.env` file. For a fresh checkout,
copy `.env.example` to `.env` and fill in the required non-secret values:

```dotenv
ARM_SUBSCRIPTION_ID=<azure-subscription-id>
TF_VAR_aks_resource_group=<aks-cluster-resource-group>
TF_VAR_aks_cluster_name=<existing-aks-cluster>
```

Use the **cluster resource group**, never the AKS node resource group.
Terraform uses the standard `ARM_*` values for authentication and deploys APIM
into `ARM_SUBSCRIPTION_ID`; there is no duplicate APIM subscription setting.
AKS defaults to that same subscription. Add `TF_VAR_aks_subscription_id` to `.env`
only when the cluster is in a different subscription.

Existing shell values with the same names take precedence over `.env`. The old
`AKS_CLUSTER_NAME`, `AKS_RESOURCE_GROUP`, and `AKS_SUBSCRIPTION_ID` aliases are not
used. Standard `ARM_*` authentication values can remain in your shell or be placed
in the ignored `.env`; do not commit credentials.

| Task setting | Default | Purpose |
| --- | --- | --- |
| `DEFAULT_REGION` | `canadaeast` | APIM and monitoring region; also the Terraform workspace name. |
| `TAG` | `Azure External API Management Demo` | Application tag on resource groups. |
| `GW_LOCATION` | `onpremises` | Descriptive gateway location in APIM. |
| `APIM_SKU` | `Developer` | This example permits classic Developer only. |
| `GATEWAY_NAMESPACE` | `apim-gateway` | Namespace and federated service-account subject. |

Pass a region after `--`, such as `task up -- eastus`. Use the same region and
configuration for subsequent tasks. `apply`, `plan`, `refresh`, and `down`
initialize Terraform and select/create that region's workspace. The gateway
operations reject a workspace that differs from the requested region and read
cluster details from Terraform outputs rather than your current kubectl context.

## Deployment

Run the read-only prerequisite check while preparing your AKS repository:

```bash
task check
```

It checks tools, Azure access, AKS OIDC/workload-identity settings, and API-server
connectivity. Missing prerequisites stop the flow; this example never enables
AKS features itself.

For a new deployment:

```bash
task up
```

This checks AKS, provisions APIM and federation, registers the self-hosted gateway,
assigns its probe API, validates the rendered manifest with a server-side dry run,
deploys the pinned container, waits for rollout, and calls
the probe through the Kubernetes Service proxy. The probe retries for up to five
minutes after rollout to allow configuration and identity propagation. APIM
provisioning can take 45 minutes or longer.

For an existing deployment of the old client-secret example, retain its Terraform
state and use its original region:

```bash
task migrate
```

This first completes and verifies the workload-identity deployment. Only after
success does it remove the old gateway's specifically named resources from the
`default` namespace, if different from the new namespace. It does not modify app
registrations or revoke their credentials; retire any old gateway application
separately using a directory-authorized identity. If legacy `azuread_*` resources
are already in Terraform state, removing them also requires directory permissions.
A failed app-creation attempt with no such state can simply resume with `task up`.
Legacy `GW_CLIENT_ID` and `GW_CLIENT_SECRET` entries in `.env` are no longer used;
`.env` now supplies deployment settings instead.

## Task commands

| Command | Purpose |
| --- | --- |
| `task` | List available tasks. |
| `task check` | Read-only prerequisite and connectivity checks. |
| `task up` | Complete new deployment and verification. |
| `task migrate` | Complete deployment, then retire the legacy default-namespace gateway resources. |
| `task plan` | Preview Terraform changes. |
| `task apply` | Apply infrastructure and federation without deploying Kubernetes resources. |
| `task refresh` | Refresh Terraform state and outputs. |
| `task gateway` | Register/update the gateway and assign its probe API. |
| `task deploy` | Deploy the Kubernetes manifest using Terraform's recorded cluster and namespace. |
| `task verify` | Check rollout and invoke the configuration probe. |
| `task fmt` | Format this example's Terraform files. |
| `task validate` | Check formatting, Bash syntax, and Terraform configuration; initialize providers without accessing Azure. |
| `task down` | Remove the gateway's Kubernetes resources, then destroy this workspace's Terraform-managed resources. |

`task down` preserves AKS, its node resource group, the Kubernetes namespace, and
local Terraform state files. It does not delete resource groups by tag. Keep the
original configuration available for teardown. For old deployments, use
`task migrate` before relying on the new teardown flow to remove the gateway.

## Sources

- [Workload identity authentication](https://learn.microsoft.com/azure/api-management/self-hosted-gateway-enable-workload-identity)
- [AKS workload identity with a user-assigned managed identity](https://learn.microsoft.com/azure/aks/workload-identity-deploy-cluster)
- [Gateway release notes](https://github.com/Azure/api-management-self-hosted-gateway/releases)
- [Gateway image version support](https://learn.microsoft.com/azure/api-management/self-hosted-gateway-support-policies)
- [APIM v2 tier feature availability](https://learn.microsoft.com/azure/api-management/v2-service-tiers-overview#currently-unavailable-features)
