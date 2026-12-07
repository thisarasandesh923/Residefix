# Jenkins CI/CD on the lab PC

The [`Jenkinsfile`](../Jenkinsfile) in the repository root defines the CI/CD pipeline. It runs
on the lab PC's existing Jenkins (<http://localhost:8080>) and is built for a **locked-down PC**:
no `sudo`, no software installs and only the standard *Install suggested plugins* set.

```text
git push ──► GitHub ◄── checks every minute ── Jenkins on the lab PC (http://localhost:8080)
                                                 │
   Tools ─► Install ─► Test ───► Docker build ─► Smoke test ─► Push to Docker Hub ─► Deploy ─► Deploy to Azure
   Node     npm ci     backend     (only if the Jenkins          (dev-main only)       (lab PC,   (Azure VM,
                       + frontend   user can use Docker)                                port 8081) port 80)
```

| Stage | What it does |
|-------|--------------|
| Tools | Uses the PC's Node.js if it is v22 or newer. Otherwise downloads Node 24 into the Jenkins user's home folder (`~/.cache/residefix-ci`) on the first build and reuses it. Checks whether Docker is usable, and prints the branch and commit. |
| Install | `npm ci` in `backend` and `frontend` (in parallel) |
| Test | Backend: `npm test` (with a throwaway MongoDB on port 27027 when Docker is usable). Frontend: `npm run lint`, `npm test`, `npm run build` (the `dist` folder is saved with the build) |
| Docker build | `docker compose build` — **skipped** if Docker is not usable |
| Smoke test | Starts the full stack as project `residefix-ci` on port **18080**, checks `/`, `/dashboard` and `/api/health/ready`, then removes it — **skipped** if Docker is not usable |
| Push to Docker Hub | **Only on `dev-main`**, and only if the Jenkins credential `dockerhub-creds` exists (section 3): logs in with the access token, pushes `<user>/residefix-backend` and `<user>/residefix-frontend` tagged `latest`, the build number and the short commit ID, then logs out. Without the credential it is *skipped*. |
| Deploy | **Only on `dev-main`**, after everything above passed: pulls the images just pushed **from Docker Hub** (or, without Docker Hub, uses the images built on the agent), then `docker compose -p residefix up -d --wait` on port **8081**, then checks `/` and `/api/health/ready`. Only containers whose image changed are recreated. **The database is kept** (volume `residefix_mongo_data`; the pipeline never runs `down -v`). |
| Deploy to Azure | **Only on `dev-main`**, after Docker Hub, and only when `AZURE_HOST` is not empty (section 4): copies `compose.yaml` to the Azure VM over SSH, pulls the same Docker Hub images there and runs them on port **80**, then checks the public site from the lab PC. The VM's database is kept the same way. |

Without Docker the build is still green: the 3 backend API tests that need MongoDB show as
*skipped*, and the Docker build, Smoke test and Deploy stages show as *skipped*.

On any other branch the pipeline is CI only: Push to Docker Hub and Deploy show as *skipped*.

---

## What the lab PC needs

Only things a normal lab setup already has:

- Jenkins running (<http://localhost:8080>) with the standard **Pipeline** and **Git** plugins
  (installed by *Install suggested plugins*).
- An agent where the Jenkins user can run Docker (on the lab PC: **`rootless-user-agent`**).
- Internet access to github.com, nodejs.org and registry.npmjs.org.
- `tar` and `curl` or `wget` (standard on Ubuntu) — only used if Node is missing.

## 1. Create the job (once)

1. Open <http://localhost:8080> and log in.
2. **New Item** → name `Residefix-Pipeline` → **Pipeline** → OK.
3. Scroll to **Pipeline**:
   - Definition: **Pipeline script from SCM**
   - SCM: **Git**
   - Repository URL: `https://github.com/thisarasandesh923/Residefix.git`
   - Credentials: none (the repository is public)
   - Branch Specifier: `*/dev-main`
   - Script Path: `Jenkinsfile`
4. **Save**.

> If **Pipeline** is not in the *New Item* list, the Pipeline plugin is missing. Ask whoever
> manages the lab's Jenkins to install the suggested plugins; nothing else is needed.

## 2. Run it

1. Click **Build Now** (after the first build it is **Build with Parameters** → **Build**).
   The first build takes a few minutes (it may download Node, the npm packages and the
   Docker images).
2. Click the build number → **Console Output** or **Pipeline Overview** to watch it.
3. A green build means every stage passed or was skipped on purpose.
4. After a green `dev-main` build, open <http://localhost:8081> (other lab PCs:
   `http://<lab-pc-ip>:8081`; find the IP with `hostname -I`).

After the first build Jenkins checks GitHub every minute (`pollSCM` in the Jenkinsfile) and
builds — and on `dev-main` deploys — automatically when someone pushes or merges a PR.

### Build parameters

| Parameter | Default | Use it to |
|-----------|---------|-----------|
| `AGENT_LABEL` | `rootless-user-agent` | Run on another agent, e.g. `built-in` (Docker stages are then skipped) |
| `DEPLOY_PORT` | `8081` | Publish the deployed site on another port if 8081 is taken (8080 is Jenkins) |
| `FORCE_DEPLOY` | off | Push and deploy a build that is **not** from `dev-main`, e.g. to demo a feature branch |
| `DOCKERHUB_CREDENTIALS` | `dockerhub-creds` | Use a Docker Hub credential with another ID |
| `AZURE_HOST` | `residefix.indiasouthcentral.cloudapp.azure.com` | Public IP or DNS name of the Azure VM; empty skips *Deploy to Azure* |
| `AZURE_SSH_CREDENTIALS` | `azure-vm-ssh` | Use an SSH credential with another ID |

Edit the job's Branch Specifier to build another branch, then use **FORCE_DEPLOY** if that
branch should be deployed too.

### Managing the deployed site (lab PC terminal)

Run these in the job's workspace (`~/jenkins-agent/workspace/Residefix-Pipeline`):

```bash
docker compose -p residefix ps              # status of the deployed containers
docker compose -p residefix logs -f backend # follow API logs
docker compose -p residefix down            # stop the site, KEEP the data
```

> ⚠️ Never add `-v` to `down` for the `residefix` project: it deletes every account and complaint.

## 3. Docker Hub (once)

The pipeline pushes to the Docker Hub account whose username and access token are stored in
Jenkins. Nothing about the account is written in the repository.

1. Sign in at <https://hub.docker.com> with the account that should own the images.
2. **Account settings → Personal access tokens → Generate new token**, access **Read & Write**.
   Copy the token (it is shown only once). Use the token, not the account password.
3. In Jenkins: **Manage Jenkins → Credentials → System → Global credentials → Add Credentials**
   - Kind: **Username with password**
   - Username: the Docker Hub username
   - Password: the access token
   - ID: `dockerhub-creds`
4. **Create**. The next `dev-main` build shows *Docker Hub: images will be pushed as …* in
   the Tools stage and runs **Push to Docker Hub**.

The images then appear at `https://hub.docker.com/r/<user>/residefix-backend` and
`…/residefix-frontend`. Anyone can run a pushed version with the repository's `compose.yaml`:

```bash
BACKEND_IMAGE=<user>/residefix-backend:latest FRONTEND_IMAGE=<user>/residefix-frontend:latest docker compose up -d --no-build
```

> Never put the token in the Jenkinsfile, the repository or a chat message. Jenkins stores it
> encrypted and shows it as `****` in build logs.

## 4. Azure VM (once)

The public copy of ResideFix runs on an Azure VM (Ubuntu 24.04, size B2ats_v2) with the same
`compose.yaml`, pulling the images Jenkins pushed to Docker Hub. Jenkins on the lab PC deploys to
it over SSH, so the VM needs nothing from GitHub.

### Terraform + Ansible (preferred)

[`infra/README.md`](../infra/README.md) creates the VM with Terraform (from a Windows PC after
`az login`) and configures it with Ansible (from the lab PC), replacing steps 2 and 3 below. It
gives the DNS name `residefix-iac.indiasouthcentral.cloudapp.azure.com`; set `AZURE_HOST` to it.
Steps 1, 4 and 5 still apply. The portal steps and
[`scripts/azure-vm-setup.sh`](../scripts/azure-vm-setup.sh) are kept as a manual fallback.

### Manual setup (portal)

1. **SSH key (lab PC, as the user Jenkins' agent runs as):**
   `ssh-keygen -t ed25519 -f ~/.ssh/residefix_azure -N "" -C "jenkins-residefix"`.
   Only the `.pub` file is given to Azure; the private key stays on the lab PC and in Jenkins.
2. **Create the VM** in the Azure portal: image *Ubuntu Server 24.04 LTS*, authentication
   *SSH public key* → *Use existing public key* (paste `~/.ssh/residefix_azure.pub`), username
   `azureuser`, inbound ports **HTTP (80)** and **SSH (22)**. Azure for Students only allows a few
   regions (see *Policy → Assignments → Allowed resource deployment regions*).
3. **Prepare the VM once:** Azure portal → the VM → *Operations → Run command → RunShellScript*,
   paste [`scripts/azure-vm-setup.sh`](../scripts/azure-vm-setup.sh) and run it. It installs Docker
   and Compose, adds 2 GB of swap and creates `~/residefix`. It is safe to run again.
4. **Check SSH from the lab PC:** `ssh -i ~/.ssh/residefix_azure azureuser@<vm-ip> docker ps`
   must print an (empty) container list.
5. **Jenkins credential:** *Manage Jenkins → Credentials → System → Global credentials → Add
   Credentials* → Kind **SSH Username with private key**, ID `azure-vm-ssh`, Username `azureuser`,
   Private key → *Enter directly* → paste the output of `cat ~/.ssh/residefix_azure`.
6. The `AZURE_HOST` default in the Jenkinsfile is the VM's DNS name (set it to yours if you
   create another VM). The next green `dev-main` build prints *ResideFix is live on Azure: http://…*.

On the VM, `cd ~/residefix && docker compose -p residefix ps` shows the containers; the deployed
image tags are in `~/residefix/.env`. **Stop** the VM in the portal when it is not needed (a
stopped, deallocated VM is not charged for compute) and delete its resource group after the module.

> Never paste the private key into the repository or a chat message. Jenkins stores it encrypted.

## 5. Troubleshooting

| Problem | Fix |
|---------|-----|
| `Could not resolve host` / download fails in *Tools* or *Install* | The lab network blocks nodejs.org or the npm registry. Ask whether a proxy is required. |
| Docker stages and Deploy skipped but you want them | The build ran on an agent without Docker. Check `AGENT_LABEL` is `rootless-user-agent` and that the agent is online (*Manage Jenkins → Nodes*). |
| Deploy skipped on `dev-main` | The console's *Tools* stage prints `Branch: …`; it must be `origin/dev-main`. Check the job's Branch Specifier. |
| Deploy fails with `port is already allocated` | Something else uses 8081 (`docker ps`). Stop it, or build with another `DEPLOY_PORT`. |
| `port is already allocated` on 18080 or 27027 | A previous build left containers behind: `docker compose -p residefix-ci down -v` and `docker compose -p residefix-ci-mongo down -v` (throwaway CI projects, safe to delete). |
| *Push to Docker Hub* skipped on `dev-main` | The Tools stage says the credential was not found: add `dockerhub-creds` (section 3), or check the ID matches `DOCKERHUB_CREDENTIALS`. |
| `unauthorized: incorrect username or password` / `denied: requested access to the resource is denied` | The token is wrong, expired or **Read-only**. Generate a Read & Write token and update the credential. |
| *Deploy to Azure* skipped | `AZURE_HOST` is empty, the build is not on `dev-main`, or Docker Hub was skipped. |
| `Permission denied (publickey)` in *Deploy to Azure* | The `azure-vm-ssh` credential does not hold the private key that matches the public key given to the VM, or the username is not `azureuser`. |
| `Connection timed out` in *Deploy to Azure* | The VM is stopped, or port 22 is closed in its network security group, or the lab network blocks outgoing SSH. |
| `permission denied … docker.sock` on the VM | `scripts/azure-vm-setup.sh` was not run (it adds `azureuser` to the `docker` group). |
| Builds never start by themselves | Run **Build** once (the polling is registered by the first build), and check the lab PC can reach github.com. |
