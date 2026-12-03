# APIM self-hosted gateway

Scope: `Templates/APIM/self-hosted-gateway/`, an independent Terraform example.
All commands and paths below are relative to this example directory. `Readme.md`
documents setup and migration from the old client-secret deployment.

## Commands

Use Go Task (`Taskfile.yaml`), which automatically loads the ignored `.env`.
`.env.example` documents required values: `ARM_SUBSCRIPTION_ID`,
`TF_VAR_aks_resource_group`, and `TF_VAR_aks_cluster_name`. Use standard Terraform
`ARM_*` authentication values, not duplicate APIM settings. AKS uses that same
subscription unless `TF_VAR_aks_subscription_id` overrides it. Shell values with
matching names take precedence over `.env`; the old uppercase `AKS_*` input
aliases and gateway client-secret entries are not used.
Tools: Terraform >= 1.4, Azure CLI, Bash, jq, envsubst, kubectl, and potentially
kubelogin for Entra-enabled AKS.

| Command | Behavior |
| --- | --- |
| `task` | List tasks. |
| `task check` | Check prerequisites, AKS OIDC/workload identity, and Kubernetes API connectivity without changing AKS. |
| `task up -- eastus` | Provision APIM/federation, register the gateway/probe API, deploy, and verify in the `eastus` workspace. |
| `task migrate -- eastus` | Run `up`, then retire the old default-namespace gateway resources; no app-registration operations. |
| `task plan` / `task apply` | Initialize/select the region workspace, then preview/apply Terraform. |
| `task refresh` | Initialize/select the workspace and apply refresh-only changes. |
| `task gateway` | Register the APIM gateway and assign its probe API using Azure REST. |
| `task deploy` / `task verify` | Deploy to Terraform's recorded AKS cluster / check rollout and call the probe API. |
| `task fmt` / `task validate` | Format Terraform / check formatting, Bash syntax, and Terraform configuration with provider initialization but no Azure calls. |
| `task down` | Delete this gateway's Kubernetes resources and destroy Terraform-managed resources; preserve AKS, namespace, and state files. |

Region arguments after `--` default to `DEFAULT_REGION=canadaeast`. Apply/plan/
refresh/down select that workspace. Other gateway tasks refuse a mismatched
workspace. Keep settings consistent across commands. `GATEWAY_NAMESPACE` defaults
to `apim-gateway`; `GW_LOCATION=onpremises` is descriptive metadata, not an Azure
deployment region. The configuration probe is the targeted runtime check:
`task verify -- <region>`.

## Architecture

- Root `.tf` files form one Terraform module. `main.tf` derives names and CIDRs;
  `references.tf` creates random inputs and retrieves the caller IP for NSG rules.
- `apim.tf` provisions classic `Developer_1` APIM with VNet injection, a public IP,
  system/user-assigned identities, and an Application Insights logger. APIM v2
  service tiers are distinct from the v2 gateway container and do not support
  self-hosted gateways.
- `observability.tf` calls `modules/observability`, which creates a separate
  monitoring resource group, Log Analytics, and Application Insights.
- `aks.tf` reads only the existing AKS OIDC/workload-identity metadata through
  `data.azapi_resource.aks`. Do not add AKS provisioning or updates; the cluster is
  owned by another repository. Never operate on the AKS node resource group.
- `identity.tf` creates a dedicated user-assigned gateway managed identity and
  federates it with the AKS issuer using `azurerm_federated_identity_credential`.
  This is ARM-managed: do not introduce app registrations, AzureAD provider
  resources, or Microsoft Graph permission requirements. The subject is
  `system:serviceaccount:${var.gateway_namespace}:${local.self_hosted_gw_name}`;
  the audience is `api://AzureADTokenExchange`.
- `custom_roles.tf` and `rbac.tf` let APIM's system identity validate RBAC at
  resource-group scope and the gateway managed identity read configuration at
  APIM scope. Custom role definitions are subscription-scoped.
- `gateway-probe.tf` defines a subscription-free mock health API returning the
  gateway name. Registration assigns it to the self-hosted gateway. Verification
  calls it via the Kubernetes Service proxy, proving configuration retrieval
  without depending on public LoadBalancer allocation or an external backend.
- `outputs.tf` connects Terraform to `scripts/gateway.sh`. The script reads the
  recorded cluster/namespace, uses a disposable kubeconfig, and never changes the
  user's normal context. `create-self-hosted-gateway.sh` registers the gateway and
  probe association using stable APIM REST API `2024-05-01`.

## Coupled conventions

- Derive Azure names from `local.resource_name` (`random_pet` + `random_id`) and
  pass that root to child modules. The gateway name also names its service account.
- Preserve the public IP's lifecycle ignore for `ip_tags["FirstPartyUsage"]`:
  APIM adds this service-owned tag after attachment, and AzureRM otherwise plans
  to replace the in-use IP. Do not ignore unrelated IP configuration changes.
- Edit `deploy/self-host-gateway.yaml.tmpl`, not the ignored generated YAML.
  Workload identity requires the service-account client/tenant annotations, pod
  label `azure.workload.identity/use: "true"`, matching `serviceAccountName`, and
  `config.service.auth: workloadIdentity`. The label belongs in
  `spec.template.metadata.labels` and the service account in `spec.template.spec`,
  not the Deployment's own metadata/spec. Keep the Terraform subject in sync and
  preserve the server-side manifest dry run before apply.
- Keep uppercase Terraform output names and template placeholders consistent
  with `scripts/gateway.sh`. Its allowlisted `envsubst` must cover new placeholders.
  Cluster operations use state outputs, not the current kubectl context.
- Pin the gateway to a specific supported container release (currently `2.13.2`),
  not floating `v2`. Do not reintroduce client-secret generation or ConfigMap
  credentials; `task creds` has been removed.
- Migration removes legacy Kubernetes resources only after deployment and probe
  verification. Legacy Entra applications need separate directory-authorized
  cleanup. Teardown must remain state-scoped, not tag-based, and must not delete
  the cluster or namespace.
- Provider constraints are AzureRM `~> 4.81` and AzAPI `~> 2`.
  Update `Readme.md` and these instructions with command, topology, or auth changes.
