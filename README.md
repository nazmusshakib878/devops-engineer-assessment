# DevOps engineer assessment

This repository contains a small HTTP service, a container image, an AWS EC2 target, CI/CD, local Kubernetes manifests, monitoring, and a Linux health script. Local monitoring screenshots and Kubernetes rollout transcripts are saved in `evidence/`. The saved 2026-12-18 rollout transcript records 160 successful health requests and zero failures after adding the preStop drain. **Hosted CI/CD is verified** (GitHub Actions run 50364977532: `verify` and `release` succeeded, image published to GHCR; the AWS OIDC/SSM steps skip with a notice until the repository variables below are set). **AWS deployment itself remains unverified** — the author has no AWS account or payment card, so the Terraform/OIDC/SSM path is validated code that has not run against a real AWS account. A substitute public deployment of the same GHCR image runs on Render's free tier at https://devops-assessment-rbqy.onrender.com (`/health` returns 200; free instances spin down when idle). See the deployment status section below. See [verification status](evidence/verification.md) for checks performed on 2026-12-19.

## Architecture

```mermaid
flowchart LR
  PR[Pull request] --> CI[Lint, tests, image build and critical CVE scan]
  CI -->|main| GHCR[GHCR: multi-architecture SHA and version tags]
  GHCR -->|OIDC + SSM| EC2[EC2 Docker service]
  GHCR --> KIND[Local Kubernetes deployment, Service and HPA]
  EC2 --> CW[CloudWatch logs]
  APP[Local Compose app] -->|metrics| PROM[Prometheus]
  NODE[Node Exporter] --> PROM
  CAD[cAdvisor] --> PROM
  APP -->|Docker logs| ALLOY[Grafana Alloy]
  ALLOY --> LOKI[Loki]
  PROM --> GRAF[Grafana dashboards]
  LOKI --> GRAF
```

## Prerequisites

Node.js 22, Docker Engine with Compose v2 on Linux, Git, and (for cloud) AWS CLI v2 and Terraform >= 1.10. Kubernetes examples require kind, kubectl and optionally metrics-server. The monitoring host mounts and cAdvisor assume Linux Docker Engine; Docker Desktop runs them against its Linux VM and may require adjustments. The app itself has no npm dependencies. This directory is intended to be the **root of a new GitHub repository** so `.github/workflows` is discovered. Do not push it into an unrelated repository without considering its existing content and history.

## Run and test

```sh
cd app
npm run lint
npm test
cd ..
docker compose up --build -d
curl -fsS http://localhost:8080/
curl -fsS http://localhost:8080/health
curl -fsS http://localhost:8080/metrics
docker image inspect devops-assessment:1.0.0 --format '{{.Size}} bytes'
docker compose down
```

Measured local amd64 runtime image size: **198,959,182 bytes (189.7 MiB)** with Docker image inspect; other platforms and builds can differ. `GET /` reports the configured `APP_VERSION`; `PORT`, `LOG_LEVEL` (`debug`, `info`, `warn`, `error`, or `silent`), and `APP_ENV` are environment variables. Unknown routes use a bounded `other` path label, to prevent cardinality growth. The in-process counters reset on restart. `/health` returns 503 during graceful shutdown, and the server drains requests on SIGTERM with a ten-second deadline.

## Local observability

```sh
cp .env.example .env
# Set GRAFANA_ADMIN_USER and a strong GRAFANA_ADMIN_PASSWORD in .env.
docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up --build -d
curl -fsS http://localhost:8080/health
# Open http://localhost:3000 and sign in with the .env credentials.
```

Grafana provisions the Application, Host, and Containers dashboards and both data sources from files. Generate traffic with `for i in $(seq 1 100); do curl -fsS http://localhost:8080/ >/dev/null; done`, then allow several minutes for rate graphs. To stop, use `docker compose -f docker-compose.yml -f docker-compose.monitoring.yml down`; adding `-v` deletes stored metrics and logs. Saved screenshots: [Application](evidence/application.png), [Host](evidence/host.png), and [Containers](evidence/containers.png).

Prometheus retains data for seven days; Loki's filesystem-backed TSDB and compactor retain seven days. Alloy discovers Docker containers and forwards their logs; the Docker Compose service name is a low-cardinality Loki label. In Grafana the application panel parses JSON on demand using `{service="app"} | json`, so `level` and `path` are queryable without indexing request IDs, URLs, or user data. For an error spike, zoom to the period, inspect the application 5xx/latency graphs, then filter the adjacent log panel with `| json | status >= 500`; correlate path and time with host CPU, disk and container memory. This sample service deliberately has no error-generation endpoint: a controlled test fault must be injected in a safe environment to demonstrate a real 5xx spike.

Prometheus rules: **AppDown** waits 1 minute to tolerate a transient scrape failure; **HighErrorRate** waits 5 minutes at >5% 5xx with a minimum traffic guard; **HostDiskHigh** waits 10 minutes above 80% to provide capacity headroom without reacting to short spikes; **ContainerMemoryHigh** waits 5 minutes above 90% of a real configured limit. These are starting points, not SLO-derived production thresholds. Rules are evaluated locally; no alert delivery receiver is configured.

Only the app and Grafana publish host ports, bound to loopback. The other monitoring services use the Compose network. Node Exporter mounts the host root read-only and uses host PID visibility for host metrics; cAdvisor mounts root, `/sys`, Docker state, `/var/run`, and `/dev/disk` read-only, accesses `/dev/kmsg`, uses the host cgroup namespace, and is privileged to collect cgroup/container metrics. Alloy reads the Docker socket for discovery and logs: even a read-only socket mount grants powerful Docker API access. These are privileged monitoring components and should run only on trusted hosts. Grafana is not hardened for public exposure.

## Kubernetes

```sh
docker build -t devops-assessment:1.0.0 .
kind create cluster --name assessment
kind load docker-image devops-assessment:1.0.0 --name assessment
kubectl apply -k k8s
kubectl rollout status deployment/devops-app
kubectl get deploy,pods,svc,hpa
kubectl port-forward service/devops-app 8080:8080
# In another terminal: curl http://localhost:8080/health
```

An optional Kubernetes Secret reference demonstrates the pattern for a future external service token. The application currently requires no secret and does not use this token. If needed, create it outside Git with `kubectl create secret generic app-credentials --from-literal=token='<value>'`; use a secret manager for production. Avoid putting actual values in shell history, manifests, screenshots or commits. HPA requires a working metrics-server; kind does not install one by default.

For a rollout, build and load a second image, then run `kubectl set image deployment/devops-app app=devops-assessment:1.0.1`, `kubectl rollout status deployment/devops-app`, and `kubectl rollout undo deployment/devops-app`; verify with `kubectl rollout status` and repeated concurrent requests. `maxUnavailable: 0` plus readiness probes and a five-second preStop drain is the intended no-unavailable-replica strategy, but zero downtime depends on actual traffic and cluster capacity. The [saved rollout/rollback transcript](evidence/kubernetes-rollout.txt) records 160 successful health requests and zero failures; this is a bounded local observation, not a general availability guarantee. The original initial-run transcript remains preserved separately and records two failed requests before the drain change. On EKS use a managed ingress/load balancer with TLS, external secrets or Secrets Store CSI, IRSA or EKS Pod Identity, multiple nodes/AZs, metrics-server, node autoscaling, network policies, and a disruption budget.

## AWS Terraform and CI/CD

The EC2 path uses a public GHCR package, not ECR, so the instance needs no registry credentials. The instance needs outbound Internet for package/image downloads, SSM and CloudWatch, and inbound TCP 8080 only from your chosen CIDR; no SSH port or static AWS key is needed. It uses Amazon Linux 2023, IMDSv2, encrypted EBS, a 14-day CloudWatch log group, and the AWS-managed SSM instance policy plus a log-stream policy. The managed SSM policy is broader than a custom, tested least-privilege policy. This single instance is a demonstration, not HA production architecture.

1. Create a **new** public GitHub repository whose root contains these files. Configure branch protection and make its GHCR package public after the first image push. Do not commit `.env`, Terraform state, credentials, or real secret values.
2. Before Terraform, create or reuse a private S3 state bucket in your AWS account, with versioning, encryption, public access blocked, and appropriate access policies. Backend S3 lockfiles require read/write/delete permissions on the lock object. Use a separate key per environment. See [HashiCorp S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3).
3. Configure AWS CLI credentials using your own short-lived sign-in. Copy `terraform/staging.example.tfvars` to `terraform/staging.tfvars`; replace subnet, reviewer CIDR, region, and image with a real public GHCR SHA tag. Supply a public subnet with a route to the Internet. The image must already exist and be publicly pullable. The first main workflow may fail at deployment until the infrastructure and AWS variables are configured, even if it successfully pushes the image.
4. Run the following from `terraform/` (replace bucket/key/region with your values):

```sh
terraform init -backend-config='bucket=YOUR-STATE-BUCKET' -backend-config='key=assessment/staging.tfstate' -backend-config='region=us-east-1'
terraform fmt
terraform validate
terraform plan -var-file=staging.tfvars -out=staging.plan
terraform apply staging.plan
terraform output
```

For production use a separate tfvars file with `environment = "production"` and a **different backend state key** (`terraform init -reconfigure ...`). Review the plan and anticipated charges first. Save a sanitized successful plan/apply transcript or screenshot as evidence. After testing, use `terraform destroy -var-file=staging.tfvars`; keep the state bucket separately managed. **No plan or apply has been run here.**

5. Set up a GitHub OIDC identity provider and an AWS role with trust restricted to `aud=sts.amazonaws.com` and `sub=repo:OWNER/REPO:ref:refs/heads/main`. The role needs permission to call `ssm:SendCommand` for `AWS-RunShellScript` on only the target instance and `ssm:GetCommandInvocation` for the resulting command; account policy may require additional explicitly scoped read permissions. See [AWS OIDC trust guidance](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_create_for-idp_oidc.html). Set GitHub repository variables `AWS_ROLE_ARN`, `AWS_REGION`, and `EC2_INSTANCE_ID`. `GITHUB_TOKEN` is provided by Actions; enable package write permissions. No long-lived AWS keys are required.
6. Open a PR to trigger syntax checks, coverage, ShellCheck, Hadolint and Trivy's CRITICAL failure gate. On main, the workflow builds amd64/arm64 with cache, pushes both `sha-<full commit>` and `1.0.0`, then invokes the fixed instance deployment script via SSM and checks its result. Capture the actual successful run and SSM logs. The semantic tag is intentionally convenient and mutable; deploys use the commit SHA, which should be protected against overwrites in registry policy. The scan currently runs on the amd64 image; extend it to scan each built platform before production use.

### Deployment & rollback strategy

The host pulls the candidate before replacing the running container, then polls `/health`. On failure it recreates the prior image and returns failure to SSM. An image-pull failure leaves the existing container running. A single-container swap can cause a brief interruption, and rollback may also fail; inspect SSM command output and `/var/log/cloud-init-output.log`. Production should use multiple instances and a load balancer with health-based traffic shifting and automated rollback, plus a tested recovery plan. Rollback of the local Kubernetes deployment uses `kubectl rollout undo`.

## Linux health script

On a Linux host install `jq`, `flock` (util-linux), `procps`, coreutils and awk:

```sh
chmod +x scripts/system_health.sh
scripts/system_health.sh --help
scripts/system_health.sh --cpu 90 --mem 85 --disk 80 --json
```

It samples CPU for one second, reports memory, all filesystems, load, and five largest processes. It appends JSON lines to `health_log.txt`, rotates at 1 MiB to one previous file, locks concurrent invocations, and returns 0/1/2 for healthy/warning/critical or collection error. Critical is threshold +10 points, capped at 100. Warnings go to stderr, keeping `--json` stdout valid JSON. `LOG_FILE` chooses the writable log path. `scripts/health.cron.example` shows the five-minute cron schedule; create its log directory with appropriate ownership first. ShellCheck and a Linux-container run were completed; see [verification status](evidence/verification.md). Test cron, rotation and concurrency on the target host before deployment.

## Security considerations and design decisions

Alpine is used for a multi-stage runtime with fixed Node/Alpine versions and a non-root user. Only Node and its required runtime libraries are copied from the build stage; npm is unnecessary at runtime. Runtime has no writable root filesystem or Linux capabilities. The EC2 option is the simplest requested target; ECS/EKS would add managed scheduling, rollout control and cost. AWS credentials use IAM roles/OIDC, and Grafana credentials come from a local ignored `.env`. Pinning actions and base images by digest, regularly updating dependencies, per-platform scanning, TLS, private networking, secrets manager integration, restricted artifact access, backup/restore, and full integration tests are further production work. SSM command permission is privileged remote execution: scope the role and branch trust carefully.

## Rough AWS cost

For an illustrative 730-hour month in us-east-1, AWS lists Linux `t3.micro` at **$0.0104/hour**, or about **$7.59/month** for compute, before any credits; see [AWS T3 pricing](https://aws.amazon.com/ec2/instance-types/t3/). A public IPv4 is roughly $3.65/month at $0.005/hour; 12 GB gp3 storage, CloudWatch logs, S3 state, transfer, snapshots and CPU-credit overage are additional. A rough small-test estimate is **$12–$20/month**, not a quotation and not an HA production architecture; region, usage and free-tier eligibility change costs. Check current AWS pricing before provisioning.

## What I would improve with more time

Run and capture all integration evidence; pin action and container digests; add release version automation and per-platform scanning; add HA deployments, real SLO-based alerts and a receiver; provision an isolated VPC, TLS and managed secrets; test disaster recovery and graceful shutdown under load; and build an automated end-to-end deployment/rollback test.

## AI disclosure

OpenAI Codex assisted in writing and reviewing this project. The candidate should inspect, understand, test, and accurately disclose the parts used before submission.

## Deployment status

- **CI/CD (verified):** On push to `main`, `verify` runs lint, tests, ShellCheck, Terraform validation, hadolint and a Trivy critical-vulnerability scan; `release` builds a multi-architecture image and publishes `ghcr.io/nazmusshakib878/devops-engineer-assessment:sha-<commit>` and `:1.0.0` to GHCR. The image is public and anonymously pullable.
- **AWS EC2 target (code complete, not executed):** `terraform/` provisions a t3.micro AL2023 instance (SSM instance role, CloudWatch log group, security group limited to a reviewer CIDR) whose user-data installs Docker and runs `/usr/local/bin/deploy-assessment <image>` (pull, replace container, `/health` check, automatic rollback to the previous image on failure). The workflow assumes an IAM role via GitHub OIDC (trust scoped to this repository's `main` branch) and deploys through SSM `AWS-RunShellScript`. To enable it: create the OIDC provider and role, run the Terraform staging deployment, then set the repository variables `AWS_ROLE_ARN`, `AWS_REGION` and `EC2_INSTANCE_ID`. Until those variables exist, the AWS steps skip with a notice and the pipeline still succeeds. This path has not been run against a real AWS account because the author has no AWS account or payment card; it is presented as validated, ready-to-run code, not as a completed deployment. The staging configuration's apply is verified in CI against Terraform's mock AWS provider (`terraform/tests/staging.tftest.hcl`, `terraform-test` workflow, run 50370877935) with assertions on the security group, IMDSv2, disk encryption, log retention and SSM policy.
- **Substitute public deployment (verified):** The published GHCR image is deployed on Render's free tier at https://devops-assessment-rbqy.onrender.com with health check `/health` (200 `{"status":"ok"}`). A rollback test redeployed the previous image tag and then rolled forward to the newer tag, with `/health` returning 200 after each deploy (details and caveats in [verification status](evidence/verification.md)). Free instances spin down when idle, so the first request can be slow.
- **Kubernetes/HPA (verified):** Manifests, rollout and rollback are evidenced locally on kind (see `evidence/`); HPA autoscaling is verified in CI by the `k8s-hpa-test` workflow (kind + Metrics Server + hey load generation; run 50368797908 scaled above the 2-replica baseline).
- **Secrets:** No secret or credential is committed. AWS access uses OIDC short-lived credentials; configuration is via repository variables only.
