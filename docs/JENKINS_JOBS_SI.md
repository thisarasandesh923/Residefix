# Lab PC එකේ Jenkins pipelines 2 හදන විදිහ (CI + CD)

කලින් තිබුණේ **එක job එකයි** (`Residefix-Pipeline`). ඒකේ CI එකයි CD එකයි දෙකම තිබුණා.
දැන් ඒක **jobs 2කට** කඩනවා:

| Job | File | කරන දේ | Start වෙන්නේ |
|---|---|---|---|
| **Residefix-CI** | [`Jenkinsfile.ci`](../Jenkinsfile.ci) | Tools → Install → Test → Docker build → Smoke test → Push to Docker Hub | GitHub එකේ අලුත් commit එකක් ආවම (විනාඩියකට සැරයක් check කරනවා) |
| **Residefix-CD** | [`Jenkinsfile.cd`](../Jenkinsfile.cd) | Prepare → Deploy to lab (8081) → Deploy to Azure (80) | CI එක `dev-main` එකේ pass වෙලා Docker Hub එකට push කළාම, CI එකෙන්ම auto start කරනවා |

```
git push ──► Residefix-CI ──(pass + push, dev-main)──► Residefix-CD
             test, build,        IMAGE_TAG = CI build no.     lab :8081
             Docker Hub push                                   Azure :80
```

💡 **ඇයි කඩන්නේ?** CI එකේ වැඩේ code එක හරිද කියලා check කරලා image එක හදන එක. CD එකේ වැඩේ
**ඒ image එකම** deploy කරන එක. CD එක කිසිම දෙයක් build කරන්නේ නෑ. Docker Hub එකේ තියෙන
image එක `IMAGE_TAG` (CI build number එක) එකෙන් අඳුරගෙන pull කරනවා. ඒ නිසා:
- Report එකේ CI එකයි CD එකයි වෙන වෙනම පෙන්නන්න පුළුවන්.
- CD එක විතරක් ආයේ run කරලා පරණ version එකකට **rollback** කරන්න පුළුවන් (`IMAGE_TAG` = පරණ build number එක).

---

## Step 0 — කලින් check කරන්න

1. Lab PC එකේ Jenkins open කරන්න: <http://localhost:8080>
2. **Manage Jenkins → Nodes** එකේ `rootless-user-agent` එක **online** ද බලන්න.
3. **Manage Jenkins → Credentials** එකේ මේ 2 තියෙනවද බලන්න (කලින් හදපු ඒවා):
   - `dockerhub-creds` — Docker Hub username + access token
   - `azure-vm-ssh` — Azure VM SSH key එක (user `azureuser`)
4. GitHub එකේ `feature/cicd-terraform-ansible` branch එකේ `Jenkinsfile.ci` සහ `Jenkinsfile.cd` files තියෙනවද බලන්න.

---

## Step 1 — CI job එක හදනවා (`Residefix-CI`)

කලින් job එක **copy** කරලා හදන එක ලේසියි, එතකොට Git settings ආයේ type කරන්න ඕනේ නෑ.

1. Dashboard → **+ New Item**
2. **Enter an item name:** `Residefix-CI`
3. **Pipeline** select කරන්න.
4. පල්ලෙහාට scroll කරලා **Copy from** box එකේ `Residefix-Pipeline` type කරන්න → **OK**
5. Configure page එකේ:
   - **Description:** `ResideFix CI — test, build, push to Docker Hub`
   - **Build Triggers:** කිසිම දෙයක් tick කරන්න එපා. Polling එක `Jenkinsfile.ci` එකෙන්ම set වෙනවා.
   - **Pipeline** section එකේ:
     - Definition: **Pipeline script from SCM** (copy කරපු නිසා දැනටමත් තියෙනවා)
     - SCM: **Git**, Repository URL: `https://github.com/thisarasandesh923/Residefix.git`
     - **Branch Specifier:** `*/feature/cicd-terraform-ansible` (test කරන්න. PR එක merge වුණාට පස්සේ `*/dev-main` කරන්න)
     - **Script Path:** `Jenkinsfile.ci` ⬅️ **මේක තමයි වැදගත්ම වෙනස**
6. **Save**
7. **Build Now** එක **එක පාරක්** click කරන්න.
   > පළවෙනි build එකෙන් තමයි Jenkins එක `Jenkinsfile.ci` එකේ තියෙන parameters සහ polling ඉගෙන ගන්නේ.
   > ඊට පස්සේ තමයි **Build with Parameters** button එක පේන්නේ.

---

## Step 2 — CD job එක හදනවා (`Residefix-CD`)

1. Dashboard → **+ New Item**
2. **Enter an item name:** `Residefix-CD` ⬅️ නම හරියටම මේකම වෙන්න ඕනේ. CI එක CD එක start කරන්නේ මේ නමෙන්.
3. **Pipeline** → **Copy from:** `Residefix-Pipeline` → **OK**
4. Configure page එකේ:
   - **Description:** `ResideFix CD — deploy the images CI pushed (lab :8081, Azure :80)`
   - **Build Triggers:** ⚠️ **Poll SCM** tick වෙලා තියෙනවා නම් **untick** කරන්න.
     CD එක GitHub එක බලන්න ඕනේ නෑ, CI එක තමයි ඒක start කරන්නේ.
   - **Pipeline** section එකේ:
     - **Branch Specifier:** `*/feature/cicd-terraform-ansible` (පස්සේ `*/dev-main`)
     - **Script Path:** `Jenkinsfile.cd`
5. **Save**
6. **Build Now** එක **එක පාරක්** click කරන්න (parameters register වෙන්න).
   > මේ පළවෙනි build එක default `IMAGE_TAG=latest` එකෙන් run වෙනවා. ඒ කියන්නේ Docker Hub එකේ දැනට තියෙන
   > `latest` images ටිකම lab එකටයි Azure එකටයි deploy කරනවා. දැනට live තියෙන version එකමයි, ඒ නිසා කිසි වෙනසක් නෑ.

---

## Step 3 — CI → CD එකට test කරනවා

Feature branch එක `dev-main` නෙවෙයි. ඒ නිසා සාමාන්‍යයෙන් CI එක Docker Hub එකට push කරන්නේ නෑ, CD එකත් start කරන්නේ නෑ.
Test කරන්න **FORCE_PUSH** එක පාවිච්චි කරනවා:

1. `Residefix-CI` → **Build with Parameters**
2. ✅ **FORCE_PUSH** tick කරන්න → **Build**
3. CI stages 6ම 🟢 වෙනකම් ඉන්න (විනාඩි 5–10).
   Console Output එකේ අගට මෙහෙම එනවා:
   ```
   CI passed. Starting Residefix-CD with IMAGE_TAG=<CI build number>
   ```
4. `Residefix-CD` job එකට යන්න. අලුත් build එකක් auto start වෙලා තියෙනවා:
   - Build එක ළඟ **"Started by upstream project Residefix-CI"** කියලා තියෙනවා.
   - Description එකේ `images :<CI build number>` කියලා තියෙනවා.
5. CD stages 🟢 වුණාම බලන්න:
   - Lab: <http://localhost:8081>
   - Azure: <http://residefix.indiasouthcentral.cloudapp.azure.com> (`http://` type කරන්න)

### Rollback (CD එක විතරක්)

`Residefix-CD` → **Build with Parameters** → `IMAGE_TAG` = පරණ හොඳ CI build number එක → **Build**.
CI එක ආයේ run වෙන්නේ නෑ. Docker Hub එකේ තියෙන පරණ image එක deploy වෙනවා.

---

## Step 4 — PR එක `dev-main` එකට merge වුණාට පස්සේ

1. **පරණ job එක disable කරන්න:** `Residefix-Pipeline` → **Disable Project**.
   නැත්නම් පරණ job එකයි අලුත් jobs දෙකයි දෙකම එකම commit එක deploy කරන්න හදනවා.
   (Delete කරන්න එපා. ඒකේ පරණ build history එක report එකට ඕනේ වෙයි.)
2. `Residefix-CI` → Configure → Branch Specifier: `*/dev-main` → Save
3. `Residefix-CD` → Configure → Branch Specifier: `*/dev-main` → Save
4. `dev-main` එකට පොඩි commit එකක් push කරලා බලන්න: **CI auto start → pass → CD auto start → sites update**.

---

## Errors ආවොත්

| Error / ලක්ෂණය | හේතුව | විසඳුම |
|---|---|---|
| **Build with Parameters** button එක නෑ | Job එක තාම එක පාරක්වත් run වෙලා නෑ | **Build Now** එක පාරක් click කරන්න |
| CI pass, හැබැයි CD start වුණේ නෑ, log එකේ `No Docker Hub push on this branch` | Feature branch එකක්, FORCE_PUSH නෑ | FORCE_PUSH tick කරලා run කරන්න, නැත්නම් `dev-main` |
| `Could not start 'Residefix-CD'` | CD job එකේ නම වෙනස් | Job එකේ නම හරියටම `Residefix-CD` කරන්න, නැත්නම් CI එකේ `CD_JOB` parameter එක වෙනස් කරන්න |
| CD එක `IMAGE_TAG=latest` එකෙන් run වුණා | CD job එක තාම parameters ඉගෙන ගෙන නෑ | CD එක **Build Now** එකෙන් එක පාරක් run කරන්න (Step 2.6) |
| CD එක හැම විනාඩියකම තනියම run වෙනවා | Copy කරද්දී Poll SCM එකත් ආවා | CD → Configure → Build Triggers → Poll SCM untick |
| Docker stages *skipped* | Build එක Docker නැති node එකක run වුණා | `AGENT_LABEL` = `rootless-user-agent`, agent එක online ද බලන්න |
| `manifest unknown` / `not found` (CD pull) | ඒ `IMAGE_TAG` එක Docker Hub එකේ නෑ | Docker Hub එකේ තියෙන tag එකක් දෙන්න (CI build number එකක් හෝ `latest`) |
| Deploy to Azure `Connection timed out` | Azure VM එක stop කරලා | Azure portal එකෙන් VM එක **Start** කරන්න |
