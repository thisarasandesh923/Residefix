# Jenkins pipelines 2 හදන විදිහ (CI + CD)

```text
CI:  GitHub push → Clone → Build images → Push to Docker Hub
CD:  Clone → Terraform (VM එක) → Ansible (Docker install → pull → run) → Website
```

| Job | File | Run වෙන්නේ |
|---|---|---|
| **Residefix-CI** | [`Jenkinsfile.ci`](../Jenkinsfile.ci) | තනියම. විනාඩියකට සැරයක් GitHub එක බලනවා |
| **Residefix-CD** | [`Jenkinsfile.cd`](../Jenkinsfile.cd) | තනියම, `Residefix-CI` pass වුණාම. අතිනුත් run කරන්න පුළුවන් |

Lab PC එකේ Jenkins: <http://localhost:8080>. Website: <http://residefix-iac.indiasouthcentral.cloudapp.azure.com>

---

## 1. ඕන දේවල්

- Agent එක: `rootless-user-agent` **online** (Manage Jenkins → Nodes). ඒකේ Docker, Terraform 1.14+ සහ Ansible තියෙන්න ඕනේ.
- Credentials (Manage Jenkins → Credentials). IDs හරියටම මේ විදිහට:

| ID | Kind | මොකක්ද |
|---|---|---|
| `dockerhub-creds` | Username with password | Docker Hub username + access token (Read & Write) |
| `azure-vm-ssh` | SSH Username with private key | VM එකට යන key එක, user `azureuser` |
| `azureclientid` | Secret text | Service principal එකේ `appId` |
| `azureclientsecret` | Secret text | Service principal එකේ `password` |
| `azuretenantid` | Secret text | Service principal එකේ `tenant` |
| `azuresubscriptionid` | Secret text | Azure subscription ID |

**Service principal** එක කියන්නේ Jenkins එකට Azure එකට login වෙන්න හදපු වෙනම account එකක්. හදන්නේ එක පාරයි:

```text
az ad sp create-for-rbac --name residefix-jenkins --role Contributor --scopes /subscriptions/<subscription ID>
```

⚠️ මේ අගයන් GitHub එකට හරි chat එකකට හරි දාන්න එපා.

## 2. Jobs හදන විදිහ

**New Item** → නම → **Pipeline** → **OK**. Jobs දෙකටම settings එකමයි, **Script Path** එක විතරයි වෙනස්:

| Field | Residefix-CI | Residefix-CD |
|---|---|---|
| Triggers | මුකුත් tick කරන්න එපා | මුකුත් tick කරන්න එපා |
| Definition | Pipeline script from SCM | Pipeline script from SCM |
| SCM | Git | Git |
| Repository URL | `https://github.com/thisarasandesh923/Residefix.git` | `https://github.com/thisarasandesh923/Residefix.git` |
| Branch Specifier | `*/dev-main` | `*/dev-main` |
| **Script Path** | `Jenkinsfile.ci` | `Jenkinsfile.cd` |

**Save** → **Build Now**. Jobs දෙකම මුලින් එක පාරක් අතින් run කරන්න ඕනේ. CI එකේ polling එකයි, CI → CD auto start එකයි වැඩ කරන්නේ ඊට පස්සේ.

පරණ `Residefix-Pipeline` job එක **Disable** කරන්න. නැත්නම් ඒකත් `dev-main` එකේ හැම commit එකක්ම build කරනවා.

## 3. CI එකේ stages

1. **Clone from GitHub:** code එක ගන්නවා.
2. **Build Docker images:** `docker compose build`.
3. **Push to Docker Hub:** `residefix-backend` සහ `residefix-frontend`, tags `ci-<build අංකය>` සහ `latest`.

Tests සහ lint run වෙන්නේ GitHub Actions වල ([`ci.yml`](../.github/workflows/ci.yml)).

## 4. CD එකේ stages

1. **Clone from GitHub**
2. **Terraform: create VM:** `init` → `plan` → `apply`. VM එක නැත්නම් හදනවා, තියෙනවා නම් "No changes".
3. **Terraform: start VM:** නවත්තලා තියෙනවා නම් on කරනවා.
4. **Ansible: deploy app:** [`playbook.yml`](../infra/ansible/playbook.yml) එකෙන් Docker install කරලා, images pull කරලා, app එක run කරලා, website එක වැඩද කියලා බලනවා.

## 5. Demo

1. Code එකේ වෙනසක් කරලා push කරන්න → `Residefix-CI` තනියම run වෙනවා.
2. CI එක green වුණාම `Residefix-CD` තනියම run වෙලා `latest` images deploy කරනවා.
3. CD එකත් green වුණාම website එක refresh කරන්න.

**Rollback:** `Residefix-CD` → **Build with Parameters** → `IMAGE_TAG` එකට පරණ version එකක් දෙන්න, උදාහරණයක් විදිහට `ci-1`.

💰 වැඩ ඉවර වුණාම Azure portal → `residefix-iac-vm` → **Stop**. CD එක run වෙන හැම පාරකම (ඒ කියන්නේ CI pass වෙන හැම push එකකින්ම) VM එක ආයේ on වෙනවා.

## 6. Errors

| Error | විසඳුම |
|---|---|
| `ERROR: azure...` / `Could not find credentials entry` | Credential ID එක හරියටම ගැළපෙනවද බලන්න |
| `AADSTS700016` | `azureclientid` හරි `azuretenantid` හරි අගය වැරදියි |
| `AADSTS7000215` / `invalid_client` | `azureclientsecret` අගය වැරදියි, නැත්නම් expire වෙලා |
| `unauthorized` (Docker push) | Docker Hub token එක වැරදියි, නැත්නම් Write permission නෑ |
| `manifest unknown` | ඒ `IMAGE_TAG` එක Docker Hub එකේ නෑ |
| `Permission denied (publickey)` | `azure-vm-ssh` key එක VM එකේ key එකට ගැළපෙන්නේ නෑ |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | VM එක අලුතෙන් හදලා. Lab PC එකේ `ssh-keygen -R residefix-iac.indiasouthcentral.cloudapp.azure.com` |
