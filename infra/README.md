# Azure VM as code (Terraform + Ansible)

This folder creates and configures the Azure VM that the Jenkins *Deploy to Azure* stage deploys
to (see [docs/JENKINS.md](../docs/JENKINS.md), section 4). It replaces the portal clicks and the
copy-paste of [`scripts/azure-vm-setup.sh`](../scripts/azure-vm-setup.sh) with two commands that
can be run again at any time.

```text
Windows PC (az login)                     Lab PC (holds ~/.ssh/residefix_azure)
  terraform apply ──► Azure: residefix-iac-rg ◄── ansible-playbook ── ssh azureuser@residefix-iac...
                       VM, IP, DNS, NSG             Docker, swap, folders
                                     ▲
                                     └── Jenkins "Deploy to Azure" (AZURE_HOST)
```

| Tool | Runs on | What it does |
|------|---------|--------------|
| **Terraform** ([`terraform/`](terraform)) | Developer's Windows PC | Creates the Azure resources: resource group `residefix-iac-rg` in `indiasouthcentral`, virtual network and subnet, static Standard public IP with DNS name **`residefix-iac.indiasouthcentral.cloudapp.azure.com`**, network security group (ports **22** and **80** only), network interface and an Ubuntu 24.04 VM (`Standard_B2ats_v2`, 30 GB Standard SSD, SSH key login for `azureuser`, no password). |
| **Ansible** ([`ansible/`](ansible)) | Lab PC | Configures the VM over SSH, like `scripts/azure-vm-setup.sh`: installs `docker.io` and `docker-compose-v2`, adds 2 GB of swap, adds `azureuser` to the `docker` group and creates `~/residefix/{,backend,frontend}`. It is idempotent: a second run changes nothing. |

Terraform builds the machine; Ansible sets up what is inside it; Jenkins then deploys the app.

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

   Fill in `subscription_id` and `ssh_public_key`. For the key, run `cat ~/.ssh/residefix_azure.pub`
   on the lab PC and paste the whole line (it starts with `ssh-ed25519`). Only the public key goes
   here; the private key never leaves the lab PC and Jenkins.

3. **Create the resources:**

   ```powershell
   terraform init      # downloads the azurerm provider (once)
   terraform plan      # shows what will be created: 8 to add, 0 to change, 0 to destroy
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

   The first run ends with several `changed` tasks and prints the Docker, Compose and memory details.

4. **Run it again** to show it is idempotent: the *PLAY RECAP* must say **`changed=0`**.
5. **Verify over SSH:**

   ```bash
   ssh -i ~/.ssh/residefix_azure azureuser@residefix-iac.indiasouthcentral.cloudapp.azure.com 'docker ps && free -h'
   ```

   `docker ps` prints an empty container list (no `permission denied`) and `free -h` shows a
   **Swap** line of about 2.0Gi.

## 3. Point Jenkins at the new VM

1. Open the job → **Configure** and change the `AZURE_HOST` parameter default to
   `residefix-iac.indiasouthcentral.cloudapp.azure.com` (or change the default in the
   [`Jenkinsfile`](../Jenkinsfile) and push it to `dev-main`). For a single test, use
   **Build with Parameters** and type the new host.
2. Run a `dev-main` build. It must end with *ResideFix is live on Azure: http://residefix-iac…*.
3. Open <http://residefix-iac.indiasouthcentral.cloudapp.azure.com> to check the site.
4. Once the new VM works, delete the old portal-made resource group `residefix-rg`
   (Azure portal → *Resource groups* → `residefix-rg` → *Delete resource group*, or
   `az group delete -n residefix-rg`). This deletes the old VM, its disk and its data for good.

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

`terraform apply` recreates it all later; run the playbook again afterwards.

## Troubleshooting

| Problem | Fix |
|---------|-----|
| `SkuNotAvailable` for `Standard_B2ats_v2` | That size is not offered in the region right now. Add `vm_size = "Standard_B2s"` to `terraform.tfvars` and apply again. |
| `RequestDisallowedByPolicy` / region not allowed | Azure for Students only allows a few regions. Check *Policy → Assignments → Allowed resource deployment regions* and set `location = "<region>"` in `terraform.tfvars`; then update the host in `ansible/inventory.ini`. |
| `DnsRecordInUse` / DNS label already taken | The old portal VM uses `residefix`, so keep the default `residefix-iac`. To reuse `residefix`, delete the old `residefix-rg` first, then set `dns_label = "residefix"` (and update `inventory.ini` and `AZURE_HOST`). |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` (after `destroy` + `apply`) | The VM was recreated with a new host key. On the lab PC: `ssh-keygen -R residefix-iac.indiasouthcentral.cloudapp.azure.com`, and for Jenkins `ssh-keygen -R residefix-iac.indiasouthcentral.cloudapp.azure.com -f ~/.ssh/residefix_azure_known_hosts`. |
| `Permission denied (publickey)` in Ansible | `ssh_public_key` in `terraform.tfvars` is not the `.pub` of the lab PC's `~/.ssh/residefix_azure`. Fix it and `terraform apply` (the VM is replaced). |
| `UNREACHABLE` / connection timed out | The VM is stopped, or the lab network blocks outgoing SSH. Start the VM and try `ssh` by hand. |
| `ansible: command not found` | Activate the venv (`source ~/ansible-venv/bin/activate`) or add `~/ansible-venv/bin` to the `PATH`. |
| `az login` needed / `subscription not found` | Run `az login` again and check `subscription_id` with `az account show`. |

> ⚠️ Never commit `terraform.tfvars`, `terraform.tfstate*` or `.terraform/`. The state file holds
> resource IDs and the public key, and is the only record of what Terraform created — keep it on
> the Windows PC (they are already in `.gitignore`). Without it, delete the resource group by hand.
