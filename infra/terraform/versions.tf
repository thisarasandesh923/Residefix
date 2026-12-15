terraform {
  required_version = ">= 1.14" # 1.14 added "action" blocks

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }

  # The state lives in Azure Storage, not on one PC, so the Windows PC and the
  # lab Jenkins (CD pipeline) share it. Created once by hand (infra/README.md):
  # resource group residefix-tfstate-rg, storage account residefixtfstate7916,
  # container tfstate (blob versioning on, so old states can be restored).
  # Login: Azure CLI (az login) on a PC, or ARM_* variables in Jenkins.
  backend "azurerm" {
    resource_group_name  = "residefix-tfstate-rg"
    storage_account_name = "residefixtfstate7916"
    container_name       = "tfstate"
    key                  = "residefix-iac.tfstate"
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}
