// ResideFix — Jenkins CI/CD pipeline (Ubuntu lab PC)
//
// Every branch: backend tests, frontend lint/test/build, and (when Docker is usable)
// a Docker image build plus a full-stack smoke test on a separate port.
// dev-main only: push the images to Docker Hub (if the dockerhub-creds credential exists),
// then the Deploy stage updates the running ResideFix on port 8081 from those images.
//
// Made for a locked-down lab PC: no sudo, only the standard "suggested plugins" set.
//   - Node.js: uses the PC's node if it is v22+, otherwise downloads Node into the
//     Jenkins user's home folder (~/.cache/residefix-ci) once and reuses it.
//   - Docker:  if the Jenkins user cannot run Docker, the Docker stages are skipped
//     (shown as "skipped", not failed) and the backend API tests that need MongoDB
//     report as skipped. Everything else still runs.
// It never touches Jenkins (port 8080), and the deploy never deletes the database.
// Setup guide: docs/JENKINS.md

// Runs a shell command with the downloaded Node (if any) first on PATH.
def runSh(String cmd) {
    sh(env.NODE_BIN ? "export PATH=\"${env.NODE_BIN}:\$PATH\"\n${cmd}" : cmd)
}

// Fails the build unless the URL answers with HTTP 2xx (uses Node, so curl is not needed).
def httpCheck(String url) {
    runSh """node -e "fetch('${url}').then(async r => { console.log(r.status, '${url}'); if (!r.ok) process.exit(1); }).catch(e => { console.error(e.message); process.exit(1); })" """
}

pipeline {
    // The lab's Docker-enabled agent. Jenkins' built-in node has no Docker access, so
    // without this the Docker stages would be skipped. Change it in "Build with Parameters"
    // (e.g. to "built-in") if the agent is offline.
    agent { label "${params.AGENT_LABEL ?: 'rootless-user-agent'}" }

    parameters {
        string(name: 'AGENT_LABEL', defaultValue: 'rootless-user-agent',
               description: 'Jenkins agent (node name or label) to run on')
        string(name: 'DEPLOY_PORT', defaultValue: '8081',
               description: 'Port for the deployed ResideFix (8080 is Jenkins itself)')
        booleanParam(name: 'FORCE_DEPLOY', defaultValue: false,
                     description: 'Also push to Docker Hub and deploy when the build is not from dev-main')
        string(name: 'DOCKERHUB_CREDENTIALS', defaultValue: 'dockerhub-creds',
               description: 'ID of the Jenkins "Username with password" credential holding the Docker Hub username and access token')
        // Automatic (polled) builds use these defaults, so the VM's DNS name is the default.
        string(name: 'AZURE_HOST', defaultValue: 'residefix.indiasouthcentral.cloudapp.azure.com',
               description: 'Public IP or DNS name of the Azure VM to deploy to after Docker Hub (empty = skip Deploy to Azure)')
        string(name: 'AZURE_SSH_CREDENTIALS', defaultValue: 'azure-vm-ssh',
               description: 'ID of the Jenkins "SSH Username with private key" credential for the Azure VM')
    }

    options {
        timeout(time: 30, unit: 'MINUTES')
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
    }

    triggers {
        // The lab PC is not reachable from GitHub, so poll instead of using a webhook.
        // Set here, not in the job's Configure page: each run resets triggers to this value.
        pollSCM('* * * * *')   // every minute
    }

    environment {
        NODE_VERSION   = '24.15.0'
        // Throwaway MongoDB for the API tests (database name must contain "test").
        CI_MONGO_PORT  = '27027'
        TEST_MONGO_URI = 'mongodb://127.0.0.1:27027/residefix_test'
        // Smoke-test stack runs as its own Compose project on its own port.
        SMOKE_PROJECT  = 'residefix-ci'
        SMOKE_PORT     = '18080'
        npm_config_cache = "${WORKSPACE}/.npm-cache"
    }

    stages {
        stage('Tools') {
            steps {
                script {
                    def hasNode = sh(returnStatus: true,
                        script: 'node --version 2>/dev/null | grep -Eq "^v(2[2-9]|[3-9][0-9])\\."') == 0
                    if (!hasNode) {
                        def home = sh(returnStdout: true, script: 'echo "$HOME"').trim()
                        def nodeDir = "${home}/.cache/residefix-ci/node-v${env.NODE_VERSION}"
                        echo "Node.js 22+ not found on PATH; using ${nodeDir}"
                        sh """
                            set -e
                            if [ ! -x "${nodeDir}/bin/node" ]; then
                              case "\$(uname -m)" in
                                x86_64) ARCH=x64 ;;
                                aarch64|arm64) ARCH=arm64 ;;
                                *) echo "Unsupported CPU: \$(uname -m)"; exit 1 ;;
                              esac
                              URL="https://nodejs.org/dist/v${env.NODE_VERSION}/node-v${env.NODE_VERSION}-linux-\$ARCH.tar.gz"
                              echo "Downloading \$URL"
                              rm -rf "${nodeDir}.tmp" && mkdir -p "${nodeDir}.tmp"
                              if command -v curl >/dev/null; then curl -fsSL "\$URL" -o node.tar.gz
                              else wget -q "\$URL" -O node.tar.gz; fi
                              tar -xzf node.tar.gz -C "${nodeDir}.tmp" --strip-components=1
                              rm -f node.tar.gz
                              rm -rf "${nodeDir}" && mv "${nodeDir}.tmp" "${nodeDir}"
                            fi
                        """
                        env.NODE_BIN = "${nodeDir}/bin"
                    }

                    env.HAS_DOCKER = sh(returnStatus: true,
                        script: 'docker info >/dev/null 2>&1 && docker compose version >/dev/null 2>&1') == 0 ? 'true' : 'false'
                    if (env.HAS_DOCKER == 'true') {
                        runSh 'docker compose version'
                    } else {
                        echo 'Docker is not usable by the Jenkins user: Docker stages will be skipped and MongoDB API tests will report as skipped.'
                    }

                    // Docker Hub is optional: without the credential the push is skipped and
                    // Deploy uses the images built on this agent.
                    env.HAS_DOCKERHUB = 'false'
                    if (env.HAS_DOCKER == 'true') {
                        try {
                            withCredentials([usernamePassword(credentialsId: params.DOCKERHUB_CREDENTIALS ?: 'dockerhub-creds',
                                                              usernameVariable: 'DH_USER', passwordVariable: 'DH_TOKEN')]) {
                                env.DOCKERHUB_USER = sh(returnStdout: true, script: 'printf %s "$DH_USER"').trim()
                            }
                            env.HAS_DOCKERHUB = 'true'
                            echo "Docker Hub: images will be pushed as ${env.DOCKERHUB_USER}/residefix-backend and ${env.DOCKERHUB_USER}/residefix-frontend"
                        } catch (err) {
                            echo "Docker Hub credential '${params.DOCKERHUB_CREDENTIALS ?: 'dockerhub-creds'}' not found: the Docker Hub push will be skipped (see docs/JENKINS.md)."
                        }
                    }
                }
                runSh 'node --version && npm --version'
                echo "Branch: ${env.GIT_BRANCH ?: env.BRANCH_NAME}  Commit: ${env.GIT_COMMIT}"
            }
        }

        stage('Install') {
            parallel {
                stage('Backend deps')  { steps { dir('backend')  { runSh 'npm ci --no-audit --no-fund' } } }
                stage('Frontend deps') { steps { dir('frontend') { runSh 'npm ci --no-audit --no-fund' } } }
            }
        }

        stage('Test') {
            parallel {
                stage('Backend tests') {
                    steps {
                        script {
                            if (env.HAS_DOCKER == 'true') {
                                withEnv(["DEV_MONGO_PORT=${env.CI_MONGO_PORT}"]) {
                                    runSh "docker compose -f compose.dev.yaml -p ${env.SMOKE_PROJECT}-mongo up -d --wait --wait-timeout 120"
                                }
                            }
                        }
                        dir('backend') { runSh 'npm test' }
                    }
                    post {
                        always {
                            script {
                                if (env.HAS_DOCKER == 'true') {
                                    runSh "docker compose -f compose.dev.yaml -p ${env.SMOKE_PROJECT}-mongo down -v"
                                }
                            }
                        }
                    }
                }
                stage('Frontend lint, test, build') {
                    steps {
                        dir('frontend') {
                            runSh 'npm run lint'
                            runSh 'npm test'
                            runSh 'npm run build'
                        }
                    }
                    post {
                        success { archiveArtifacts artifacts: 'frontend/dist/**', fingerprint: true }
                    }
                }
            }
        }

        stage('Docker build') {
            when { environment name: 'HAS_DOCKER', value: 'true' }
            steps {
                runSh 'docker compose build'
            }
        }

        stage('Smoke test') {
            when { environment name: 'HAS_DOCKER', value: 'true' }
            steps {
                withEnv(["RESIDEFIX_PORT=${env.SMOKE_PORT}"]) {
                    runSh "docker compose -p ${env.SMOKE_PROJECT} up -d --wait --wait-timeout 180"
                }
                httpCheck "http://localhost:${env.SMOKE_PORT}/"
                httpCheck "http://localhost:${env.SMOKE_PORT}/dashboard"
                httpCheck "http://localhost:${env.SMOKE_PORT}/api/health/ready"
            }
            post {
                failure { runSh "docker compose -p ${env.SMOKE_PROJECT} logs --tail 100" }
                // -v is safe here: this is the throwaway CI project, not real data.
                always  { runSh "docker compose -p ${env.SMOKE_PROJECT} down -v" }
            }
        }

        // Publish the tested images to Docker Hub as <user>/residefix-backend and
        // <user>/residefix-frontend, tagged latest, the build number and the short commit.
        stage('Push to Docker Hub') {
            when {
                allOf {
                    environment name: 'HAS_DOCKERHUB', value: 'true'
                    anyOf {
                        // GIT_BRANCH is "origin/dev-main" in a Pipeline job,
                        // BRANCH_NAME is "dev-main" in a Multibranch job.
                        expression { env.GIT_BRANCH == 'origin/dev-main' || env.BRANCH_NAME == 'dev-main' }
                        expression { return params.FORCE_DEPLOY }
                    }
                }
            }
            steps {
                withCredentials([usernamePassword(credentialsId: params.DOCKERHUB_CREDENTIALS ?: 'dockerhub-creds',
                                                  usernameVariable: 'DH_USER', passwordVariable: 'DH_TOKEN')]) {
                    // Single quotes: the shell, not Groovy, expands the secrets, so they never
                    // appear in the build script or the log.
                    sh '''
                        set -e
                        printf '%s' "$DH_TOKEN" | docker login -u "$DH_USER" --password-stdin
                        SHORT_SHA=$(printf '%s' "$GIT_COMMIT" | cut -c1-7)
                        for svc in backend frontend; do
                          for tag in latest "$BUILD_NUMBER" "$SHORT_SHA"; do
                            docker tag "residefix/$svc:latest" "$DH_USER/residefix-$svc:$tag"
                            docker push "$DH_USER/residefix-$svc:$tag"
                            # Remove the local tag again so Deploy has to pull it from Docker Hub.
                            docker image rm "$DH_USER/residefix-$svc:$tag" >/dev/null
                          done
                        done
                        echo "Pushed to https://hub.docker.com/u/$DH_USER"
                    '''
                }
            }
            post {
                always { sh 'docker logout >/dev/null 2>&1 || true' }
            }
        }

        // CD: after every check above has passed on dev-main, update the running
        // ResideFix on this agent. With Docker Hub set up it pulls the images just pushed;
        // otherwise it uses the images built on this agent. Data is kept: the database
        // lives in the "residefix_mongo_data" volume, and this stage never uses `down -v`.
        stage('Deploy') {
            when {
                allOf {
                    environment name: 'HAS_DOCKER', value: 'true'
                    anyOf {
                        expression { env.GIT_BRANCH == 'origin/dev-main' || env.BRANCH_NAME == 'dev-main' }
                        expression { return params.FORCE_DEPLOY }
                    }
                }
            }
            environment {
                DEPLOY_PROJECT = 'residefix'
                RESIDEFIX_PORT = "${params.DEPLOY_PORT ?: '8081'}"
            }
            steps {
                script {
                    if (env.HAS_DOCKERHUB == 'true') {
                        env.BACKEND_IMAGE  = "${env.DOCKERHUB_USER}/residefix-backend:${env.BUILD_NUMBER}"
                        env.FRONTEND_IMAGE = "${env.DOCKERHUB_USER}/residefix-frontend:${env.BUILD_NUMBER}"
                        echo "Deploying from Docker Hub: ${env.BACKEND_IMAGE}, ${env.FRONTEND_IMAGE}"
                        runSh "docker compose -p ${env.DEPLOY_PROJECT} pull backend frontend"
                    } else {
                        echo 'Deploying the images built on this agent (Docker Hub not set up).'
                    }
                }
                echo "Deploying commit ${env.GIT_COMMIT} (${env.GIT_BRANCH}) to http://localhost:${env.RESIDEFIX_PORT}"
                // Recreates only containers whose image changed; MongoDB keeps running.
                runSh "docker compose -p ${env.DEPLOY_PROJECT} up -d --no-build --remove-orphans --wait --wait-timeout 180"
                runSh "docker compose -p ${env.DEPLOY_PROJECT} ps"
                httpCheck "http://localhost:${env.RESIDEFIX_PORT}/"
                httpCheck "http://localhost:${env.RESIDEFIX_PORT}/api/health/ready"
            }
            post {
                success {
                    echo "ResideFix is live on http://localhost:${env.RESIDEFIX_PORT} (other lab PCs: http://<lab-pc-ip>:${env.RESIDEFIX_PORT})"
                }
                failure { runSh "docker compose -p ${env.DEPLOY_PROJECT} logs --tail 100" }
            }
        }

        // CD to the cloud: the Azure VM (prepared once with scripts/azure-vm-setup.sh) runs
        // the same compose.yaml with the images just pushed to Docker Hub, on port 80.
        // Jenkins reaches it over SSH with the key in the AZURE_SSH_CREDENTIALS credential.
        // Data is kept in the VM's Docker volumes; this stage never uses `down -v`.
        stage('Deploy to Azure') {
            when {
                allOf {
                    environment name: 'HAS_DOCKERHUB', value: 'true'
                    expression { return params.AZURE_HOST?.trim() as boolean }
                    anyOf {
                        expression { env.GIT_BRANCH == 'origin/dev-main' || env.BRANCH_NAME == 'dev-main' }
                        expression { return params.FORCE_DEPLOY }
                    }
                }
            }
            environment {
                AZURE_HOST     = "${params.AZURE_HOST?.trim()}"
                BACKEND_IMAGE  = "${env.DOCKERHUB_USER}/residefix-backend:${env.BUILD_NUMBER}"
                FRONTEND_IMAGE = "${env.DOCKERHUB_USER}/residefix-frontend:${env.BUILD_NUMBER}"
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: params.AZURE_SSH_CREDENTIALS ?: 'azure-vm-ssh',
                                                   keyFileVariable: 'SSH_KEY', usernameVariable: 'SSH_USER')]) {
                    // The unquoted heredoc expands the image names here; the VM runs the rest.
                    sh '''
                        set -e
                        mkdir -p "$HOME/.ssh"
                        SSH_OPTS="-i $SSH_KEY -o BatchMode=yes -o ConnectTimeout=20 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=$HOME/.ssh/residefix_azure_known_hosts"
                        echo "Deploying $BACKEND_IMAGE and $FRONTEND_IMAGE to $SSH_USER@$AZURE_HOST"
                        scp $SSH_OPTS compose.yaml "$SSH_USER@$AZURE_HOST:residefix/compose.yaml"
                        ssh $SSH_OPTS "$SSH_USER@$AZURE_HOST" bash -s <<EOF
set -e
cd ~/residefix
printf 'BACKEND_IMAGE=%s\\nFRONTEND_IMAGE=%s\\nRESIDEFIX_PORT=80\\n' "$BACKEND_IMAGE" "$FRONTEND_IMAGE" > .env
docker compose -p residefix pull backend frontend
docker compose -p residefix up -d --no-build --remove-orphans --wait --wait-timeout 300
docker compose -p residefix ps
curl -fsS -o /dev/null -w '%{http_code} /api/health/ready on the VM\\n' http://localhost/api/health/ready
docker image prune -f >/dev/null
EOF
                    '''
                }
                // Checked from the lab PC too, so this proves the site is reachable from outside Azure.
                httpCheck "http://${env.AZURE_HOST}/"
                httpCheck "http://${env.AZURE_HOST}/api/health/ready"
            }
            post {
                success { echo "ResideFix is live on Azure: http://${env.AZURE_HOST}" }
            }
        }
    }

    post {
        success { echo 'ResideFix CI/CD passed.' }
        failure { echo 'ResideFix CI/CD failed. See the stage logs above.' }
    }
}
