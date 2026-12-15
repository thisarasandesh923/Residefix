variable "subscription_id" {
  description = "Azure subscription ID (az account show --query id -o tsv)"
  type        = string
}

variable "ssh_public_key" {
  description = "Contents of the lab PC's ~/.ssh/residefix_azure.pub (the public half only, safe to commit)"
  type        = string
  default     = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILqbCeXjdZLq4XXw/NtqV+ReAgdG5oDvsJ0NYRyq70WG jenkins-residefix"

  validation {
    condition     = can(regex("^ssh-(ed25519|rsa) ", var.ssh_public_key))
    error_message = "Paste the whole line of residefix_azure.pub, starting with ssh-ed25519 or ssh-rsa."
  }
}

variable "location" {
  description = "Azure region. Azure for Students allows India South Central for this subscription."
  type        = string
  default     = "indiasouthcentral"
}

variable "prefix" {
  description = "Name prefix for every resource"
  type        = string
  default     = "residefix-iac"
}

variable "dns_label" {
  description = "Gives <dns_label>.<location>.cloudapp.azure.com"
  type        = string
  default     = "residefix-iac"
}

variable "vm_size" {
  type    = string
  default = "Standard_B2ats_v2"
}

variable "admin_username" {
  type    = string
  default = "azureuser"
}

variable "allowed_ssh_cidr" {
  description = "Who may reach port 22. \"*\" = anywhere; narrow it to the lab's public IP (x.x.x.x/32) if you can."
  type        = string
  default     = "*"
}
