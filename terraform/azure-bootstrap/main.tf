# PERSISTENT Azure resources: registry, backup storage, GitHub identity
terraform {
  required_version = ">= 1.10"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
    random  = { source = "hashicorp/random", version = "~> 3.0" }
  }
}
provider "azurerm" {
  features {}
} # export ARM_SUBSCRIPTION_ID first

variable "location" { default = "centralindia" }
variable "github_owner" { default = "iamvaibhavsutar" }
variable "github_repo" { default = "sentinelpay" }
variable "github_owner_id" { type = number }
variable "github_repo_id" { type = number }

resource "random_string" "s" {
  length  = 6
  upper   = false
  special = false
}
resource "azurerm_resource_group" "base" {
  name     = "sentinelpay-base"
  location = var.location
}
resource "azurerm_container_registry" "acr" {
  name                = "sentinelpay${random_string.s.result}"
  resource_group_name = azurerm_resource_group.base.name
  location            = var.location
  sku                 = "Basic"
}
resource "azurerm_storage_account" "bk" {
  name                            = "spbackup${random_string.s.result}"
  resource_group_name             = azurerm_resource_group.base.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"
}
resource "azurerm_storage_container" "bk" {
  name               = "db-backups"
  storage_account_id = azurerm_storage_account.bk.id
}
resource "azurerm_user_assigned_identity" "ci" {
  name                = "sentinelpay-github-ci"
  resource_group_name = azurerm_resource_group.base.name
  location            = var.location
}
resource "azurerm_federated_identity_credential" "ci" {
  name                = "github-main"
  resource_group_name = azurerm_resource_group.base.name
  parent_id           = azurerm_user_assigned_identity.ci.id
  issuer              = "https://token.actions.githubusercontent.com"
  audience            = ["api://AzureADTokenExchange"]
  subject             = "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo}@${var.github_repo_id}:ref:refs/heads/main"
}
resource "azurerm_role_assignment" "push" {
  scope                = azurerm_container_registry.acr.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.ci.principal_id
}
data "azurerm_client_config" "me" {}

output "acr_name" { value = azurerm_container_registry.acr.name }
output "acr_id" { value = azurerm_container_registry.acr.id }
output "registry" { value = azurerm_container_registry.acr.login_server }
output "backup_account" { value = azurerm_storage_account.bk.name }
output "ci_client_id" { value = azurerm_user_assigned_identity.ci.client_id }
output "tenant_id" { value = data.azurerm_client_config.me.tenant_id }
