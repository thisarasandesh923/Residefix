output "public_ip" {
  value = azurerm_public_ip.pip.ip_address
}

output "fqdn" {
  description = "Put this in infra/ansible/inventory.ini and in Jenkins' AZURE_HOST"
  value       = azurerm_public_ip.pip.fqdn
}

output "ssh_command" {
  description = "Run on the lab PC, which holds the private key"
  value       = "ssh -i ~/.ssh/residefix_azure ${var.admin_username}@${azurerm_public_ip.pip.fqdn}"
}
