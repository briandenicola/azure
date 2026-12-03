output "SUBSCRIPTION_ID" {
  value     = data.azurerm_subscription.current.subscription_id
  sensitive = false
}

output "AZURE_TENANT_ID" {
  value     = data.azurerm_subscription.current.tenant_id
  sensitive = false
}

output "APP_NAME" {
  value     = local.resource_name
  sensitive = false
}

output "APIM_NAME" {
  value     = azurerm_api_management.this.name
  sensitive = false
}

output "SELF_HOSTED_GW_NAME" {
  value     = local.self_hosted_gw_name
  sensitive = false
}

output "APP_RESOURCE_GROUP" {
  value     = azurerm_resource_group.this.name
  sensitive = false
}

output "SELF_HOSTED_GW_CLIENT_ID" {
  value     = azurerm_user_assigned_identity.self_hosted.client_id
  sensitive = false
}

output "AKS_SUBSCRIPTION_ID" {
  value = local.aks_subscription_id
}

output "AKS_RESOURCE_GROUP" {
  value = var.aks_resource_group
}

output "AKS_CLUSTER_NAME" {
  value = var.aks_cluster_name
}

output "GATEWAY_NAMESPACE" {
  value = var.gateway_namespace
}

output "GATEWAY_PROBE_API_ID" {
  value = azurerm_api_management_api.gateway_probe.id
}