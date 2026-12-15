# Azure VM as code (Terraform + Ansible)

This folder creates the Azure VM and runs ResideFix on it. The Jenkins job **Residefix-CD**
([`Jenkinsfile.cd`](../Jenkinsfile.cd)) runs both tools; setup guide:
[docs/JENKINS_JOBS_SI.md](../docs/JENKINS_JOBS_SI.md). The commands below do the same by hand.

```text
Residefix-CD (lab PC)
  terraform apply   ──► Azure: residefix-iac-rg (VM, IP, DNS, NSG), then starts the VM
  ansible-playbook  ──► VM: Docker, swap, pull images from Docker Hub, run the app on port 80
```

| Tool | Runs on | What it does |
|------|---------|--------------|
| **Terraform** ([`terraform/`](terraform)) | Jenkins agent (or a developer's PC) | Creates the Azure resources: resource group `residefix-iac-rg` in `indiasouthcentral`, virtual network and subnet, static Standard public IP with DNS name **`residefix-iac.indiasouthcentral.cloudapp.azure.com`**, network security group (ports **22** and **80** only), network interface and an Ubuntu 24.04 VM (`Standard_B2ats_v2`, 30 GB Standard SSD, SSH key login for `azureuser`, no password). |
| **Ansible** ([`ansible/`](ansible)) | Jenkins agent (or by hand on the lab PC) | Sets up the VM over SSH: installs `docker.io` and `docker-compose-v2`, adds 2 GB of swap, adds `azureuser` to the `docker` group and creates `~/residefix`. Then it copies `compose.yaml`, pulls the images from Docker Hub, runs the app and checks the website. Safe to run again. |

Terraform builds the machine; Ansible sets up what is inside it and runs the app.

---

## Prerequisites

**Windows PC** (PowerShell, once):

```powershell
winget install Hashicorp.Terraform
winget install Microsoft.AzureCLI
```

Open a new terminal afterwards so `terraform` and `az` are on the `PATH`.

**Lab PC** (Ubuntu, no `sudo` needed):

```bash
python3 -m venv ~/ansible-venv && ~/ansible-venv/bin/pip install ansible
echo 'export PATH="$HOME/ansible-venv/bin:$PATH"' >> ~/.bashrc && source ~/.bashrc
ansible --version
```

If `python3 -m venv` fails (the `python3-venv` package is missing), use
`python3 -m pip install --user --break-system-packages ansible` instead (it installs into `~/.local/bin`).

The lab PC must already have the SSH key pair `~/.ssh/residefix_azure` (docs/JENKINS.md, section 4,
step 1). The same key is used by Jenkins, so the `azure-vm-ssh` credential does not change.

## 1. Create the VM (Windows PC)

1. **Log in to Azure:**

   ```powershell
   az login
   az account show --query id -o tsv   # the subscription ID
   ```

2. **Create `terraform.tfvars`** (git-ignored) from the example:

   ```powershell
   cd infra\terraform
   copy terraform.tfvars.example terraform.tfvars
   ```

   Fill in `subscription_id`. `ssh_public_key` has a default in `variables.tf`; to use another key, run `cat ~/.ssh/residefix_azure.pub`
   on the lab PC and paste the whole line (it starts with `ssh-ed25519`). Only the public key goes
   here; the private key never leaves the lab PC and Jenkins.

3. **Create the resources:**

   ```powershell
   terraform init      # downloads the azurerm provider (once)
   terraform plan      # shows what will change; "No changes" if the VM already exists
   terraform apply     # type "yes"; takes about 2 minutes
   ```

4. **Read the outputs** (again at any time with `terraform output`):

   | Output | Example |
   |--------|---------|
   | `public_ip` | `20.x.x.x` |
   | `fqdn` | `residefix-iac.indiasouthcentral.cloudapp.azure.com` |
   | `ssh_command` | `ssh -i ~/.ssh/residefix_azure azureuser@residefix-iac...` |

   The `fqdn` is already the host in [`ansible/inventory.ini`](ansible/inventory.ini). If you changed
   `dns_label` or `location`, update `inventory.ini` to match.

## 2. Configure the VM (lab PC)

1. **Get the files:** `git pull` in the repository on the lab PC.
2. **Check Ansible can reach the VM:**

   ```bash
   cd infra/ansible
   ansible azure -m ping      # expect: "ping": "pong"
   ```

3. **Run the playbook:**

   ```bash
   ansible-playbook playbook.yml
   ```

   It deploys the `latest` images; add `-e image_tag=ci-1` for another version.

4. **Verify over SSH:**

   ```bash
   ssh -i ~/.ssh/residefix_azure azureuser@residefix-iac.indiasouthcentral.cloudapp.azure.com 'docker ps && free -h'
   ```

   `docker ps` lists the three ResideFix containers and `free -h` shows a
   **Swap** line of about 2.0Gi.

## 3. Remove the old VM

Once the new VM works and nobody needs the old one, delete the old portal-made resource group
`residefix-rg` (Azure portal → *Resource groups* → `residefix-rg` → *Delete resource group*).
This deletes the old VM, its disk and its data for good.

> The new VM starts with an empty database. Accounts and complaints on the old VM are not copied.

## Cost

Azure for Students credit, prices approximate:

| Item | Cost |
|------|------|
| VM `Standard_B2ats_v2` | ~$0.006 per hour while running (nothing while stopped and deallocated) |
| Static public IP (Standard) | ~$3.60 per month, also while the VM is stopped |
| 30 GB Standard SSD | ~$2–3 per month, also while the VM is stopped |

Stop the VM in the portal (or `az vm deallocate -g residefix-iac-rg -n residefix-iac-vm`) when it
is not needed. To remove **everything** this folder created, run on the Windows PC:

```powershell
cd infra\terraform
terraform destroy    # type "yes"
```

The next Residefix-CD build creates it all again, with an empty database.

## Troubleshooting

| Problem | Fix |
|---------|-----|
| `SkuNotAvailable` for `Standard_B2ats_v2` | That size is not offered in the region right now. Add `vm_size = "Standard_B2s"` to `terraform.tfvars` and apply again. |
| `RequestDisallowedByPolicy` / region not allowed | Azure for Students only allows a few regions. Check *Policy → Assignments → Allowed resource deployment regions* and set `location = "<region>"` in `terraform.tfvars`; then update the host in `ansible/inventory.ini`. |
| `DnsRecordInUse` / DNS label already taken | The old portal VM uses `residefix`, so keep the default `residefix-iac`. To reuse `residefix`, delete the old `residefix-rg` first, then set `dns_label = "residefix"` (and update `inventory.ini`). |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` (after `destroy` + `apply`) | The VM was recreated with a new host key. On the lab PC: `ssh-keygen -R residefix-iac.indiasouthcentral.cloudapp.azure.com`. |
| `Permission denied (publickey)` in Ansible | `ssh_public_key` (`variables.tf` or `terraform.tfvars`) is not the `.pub` of the lab PC's `~/.ssh/residefix_azure`. Fix it and `terraform apply` (the VM is replaced). |
| `UNREACHABLE` / connection timed out | The VM is stopped, or the lab network blocks outgoing SSH. Start the VM and try `ssh` by hand. |
| `ansible: command not found` | Activate the venv (`source ~/ansible-venv/bin/activate`) or add `~/ansible-venv/bin` to the `PATH`. |
| `az login` needed / `subscription not found` | Run `az login` again and check `subscription_id` with `az account show`. |

> ⚠️ Never commit `terraform.tfvars`, `terraform.tfstate*` or `.terraform/` (they are in `.gitignore`).
> The state lives in Azure Storage (`versions.tf`), shared by Jenkins and developers. Do not delete
> the resource group `residefix-tfstate-rg`.
