resource "azurerm_user_assigned_identity" "apim" {
  name                = "${local.apim_name}-identity"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
}

resource "azurerm_user_assigned_identity" "self_hosted" {
  name                = "${local.self_hosted_gw_name}-identity"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
}

resource "azurerm_federated_identity_credential" "self_hosted" {
  name                      = "${local.self_hosted_gw_name}-aks"
  user_assigned_identity_id = azurerm_user_assigned_identity.self_hosted.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = data.azapi_resource.aks.output.properties.oidcIssuerProfile.issuerURL
  subject                   = "system:serviceaccount:${var.gateway_namespace}:${local.self_hosted_gw_name}"
}
