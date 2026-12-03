variable "region" {
  description = "The location for this application deployment"
}

variable "tags" {
  description = "Tags to apply to Resource Group"
}

variable "apim_sku" {
  description = "The SKU name for the API Management service"
  default     = "Developer"
  validation {
    condition     = contains(["Developer"], var.apim_sku)
    error_message = "This example uses classic Developer APIM; v2 service tiers do not support self-hosted gateways."
  }
}

variable "apim_virtual_network_type" {
  description = "The type of virtual network configuration for the APIM instance. Possible values 'External' or 'Internal'"
  default     = "External"
  validation {
    condition     = contains(["External", "Internal"], var.apim_virtual_network_type)
    error_message = "The virtual network type must be 'External' or 'Internal'"
  }

}
variable "aks_subscription_id" {
  description = "Optional AKS subscription override; defaults to the Terraform provider's subscription"
  type        = string
  default     = null
}

variable "aks_resource_group" {
  description = "Resource group containing the existing AKS cluster, not its node resource group"
  type        = string
}

variable "aks_cluster_name" {
  description = "Name of the existing AKS cluster to read; this example does not manage AKS"
  type        = string
}

variable "gateway_namespace" {
  description = "Kubernetes namespace used in the gateway's federated identity subject"
  type        = string
  default     = "apim-gateway"

  validation {
    condition     = length(var.gateway_namespace) <= 63 && can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.gateway_namespace))
    error_message = "The gateway namespace must be a Kubernetes DNS label of at most 63 characters."
  }
}
