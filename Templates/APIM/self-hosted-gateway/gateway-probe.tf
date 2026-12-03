resource "azurerm_api_management_api" "gateway_probe" {
  name                  = "${local.apim_name}-probe"
  resource_group_name   = azurerm_resource_group.this.name
  api_management_name   = azurerm_api_management.this.name
  revision              = "1"
  display_name          = "Self-hosted gateway configuration probe"
  path                  = "gateway-probe"
  protocols             = ["http", "https"]
  subscription_required = false
}

resource "azurerm_api_management_api_operation" "gateway_probe" {
  operation_id        = "health"
  api_name            = azurerm_api_management_api.gateway_probe.name
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this.name
  display_name        = "Check gateway configuration"
  method              = "GET"
  url_template        = "/health"
}

resource "azurerm_api_management_api_operation_policy" "gateway_probe" {
  api_name            = azurerm_api_management_api.gateway_probe.name
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this.name
  operation_id        = azurerm_api_management_api_operation.gateway_probe.operation_id
  xml_content         = <<-XML
    <policies>
      <inbound>
        <base />
        <return-response>
          <set-status code="200" reason="OK" />
          <set-header name="Content-Type" exists-action="override">
            <value>application/json</value>
          </set-header>
          <set-body>{"gateway":"${local.self_hosted_gw_name}"}</set-body>
        </return-response>
      </inbound>
      <backend><base /></backend>
      <outbound><base /></outbound>
      <on-error><base /></on-error>
    </policies>
  XML
}
