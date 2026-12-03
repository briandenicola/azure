locals {
  aks_subscription_id = coalesce(var.aks_subscription_id, data.azurerm_client_config.current.subscription_id)
}

data "azapi_resource" "aks" {
  type        = "Microsoft.ContainerService/managedClusters@2025-01-01"
  resource_id = "/subscriptions/${local.aks_subscription_id}/resourceGroups/${var.aks_resource_group}/providers/Microsoft.ContainerService/managedClusters/${var.aks_cluster_name}"

  response_export_values = [
    "properties.oidcIssuerProfile",
    "properties.securityProfile.workloadIdentity",
  ]

  lifecycle {
    postcondition {
      condition = (
        try(self.output.properties.oidcIssuerProfile.enabled, false) == true &&
        try(self.output.properties.securityProfile.workloadIdentity.enabled, false) == true &&
        try(startswith(self.output.properties.oidcIssuerProfile.issuerURL, "https://"), false)
      )
      error_message = "The existing AKS cluster must have OIDC and workload identity enabled with a valid issuer URL. Configure AKS in its owning repository; this example only reads cluster metadata."
    }
  }
}
