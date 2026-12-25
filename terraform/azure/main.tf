# EPHEMERAL Azure lab stack (the second cloud / DR site)
terraform {
  required_version = ">= 1.10"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
    random  = { source = "hashicorp/random", version = "~> 3.0" }
  }
}
provider "azurerm" {
  features {}
}

variable "location" { default = "centralindia" }
variable "db_location" { default = "centralindia" } # change if Postgres is restricted for your subscription
variable "vm_size" { default = "Standard_B2s_v2" }  # 2 vCPU; free trial allows 4 vCPU in total
variable "k8s_version" { default = "1.36" }
variable "acr_id" { type = string }
variable "my_ip_cidr" { type = string }

resource "azurerm_resource_group" "lab" {
  name     = "sentinelpay-lab"
  location = var.location
}
resource "azurerm_virtual_network" "vnet" {
  name                = "sentinelpay"
  address_space       = ["10.30.0.0/16"]
  location            = var.location
  resource_group_name = azurerm_resource_group.lab.name
}
resource "azurerm_subnet" "aks" {
  name                 = "aks"
  resource_group_name  = azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.30.0.0/22"]
}
resource "azurerm_kubernetes_cluster" "aks" {
  name                = "sentinelpay"
  location            = var.location
  resource_group_name = azurerm_resource_group.lab.name
  dns_prefix          = "sentinelpay"
  kubernetes_version  = var.k8s_version
  sku_tier            = "Free" # control plane costs nothing

  default_node_pool {
    name           = "system"
    vm_size        = var.vm_size
    node_count     = 2
    vnet_subnet_id = azurerm_subnet.aks.id
    # Free trial has no spare vCPU for a surge node: upgrades and resizes need pay-as-you-go quota
  }
  identity { type = "SystemAssigned" }
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    service_cidr        = "10.40.0.0/16"
    dns_service_ip      = "10.40.0.10"
  }
  api_server_access_profile {
    authorized_ip_ranges = [var.my_ip_cidr]
  }
}
resource "azurerm_role_assignment" "pull" {
  scope                            = var.acr_id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.aks.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}
resource "azurerm_role_assignment" "network" {
  scope                = azurerm_subnet.aks.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_kubernetes_cluster.aks.identity[0].principal_id
}

resource "random_string" "s" {
  length  = 6
  upper   = false
  special = false
}
resource "random_password" "db" {
  length  = 24
  special = false
}
resource "azurerm_postgresql_flexible_server" "pg" {
  name                          = "sentinelpay-${random_string.s.result}"
  resource_group_name           = azurerm_resource_group.lab.name
  location                      = var.db_location
  version                       = "17"
  administrator_login           = "payadmin"
  administrator_password        = random_password.db.result
  sku_name                      = "B_Standard_B1ms"
  storage_mb                    = 32768
  public_network_access_enabled = true # lab shortcut; see docs: use a private endpoint in prod
  lifecycle { ignore_changes = [zone] }
}
resource "azurerm_postgresql_flexible_server_database" "db" {
  name      = "payments"
  server_id = azurerm_postgresql_flexible_server.pg.id
}
resource "azurerm_postgresql_flexible_server_firewall_rule" "azure" {
  name             = "allow-azure-services"
  server_id        = azurerm_postgresql_flexible_server.pg.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

output "db_host" { value = azurerm_postgresql_flexible_server.pg.fqdn }
output "db_password" {
  value     = random_password.db.result
  sensitive = true
}
