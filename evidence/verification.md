# Verification status — 2026-12-19 (Asia/Dhaka)

Checks performed during this session:

- Node syntax checks and four application tests passed on Windows and during the Linux image build. The new regression test confirms a malformed request target returns 400 and does not terminate the service.
- Docker image `devops-assessment:local` built successfully. In a temporary read-only container with all capabilities dropped, `/`, `/health`, and `/metrics` returned 200. The process ran as UID 1000.
- Combined application/monitoring Compose configuration validated; Kubernetes manifests rendered with `kubectl kustomize`.
- Terraform 1.10.5 container reported `Success! The configuration is valid.` Terraform formatting was applied. No AWS plan or apply was performed.
- The existing local kind cluster reported two ready application replicas. HPA CPU metrics were unknown, so autoscaling is not verified.
- Prometheus configuration and all four alert rules passed `promtool`; app, cAdvisor and node-exporter scrape targets were all up.
- ShellCheck passed in an Alpine Linux container. The health script produced JSON with `exit_code: 2` and a critical disk warning: the mounted workspace filesystem reported 94% usage. This is a real capacity warning; no files were removed. Rotation, cron execution and concurrent invocation were not exercised.

Existing evidence from the preceding work:

- `kubernetes-rollout.txt` records the 2026-12-18 rollout/rollback with 160 successful requests and zero failures after the drain change. This was not repeated during this session.
- `kubernetes-initial-rollout.txt` is preserved as originally captured, including its mixed encoding; it records 98 successful requests and two failures before that change.
- Application, host and container dashboard PNGs are present in this directory.

Remaining external prerequisites: a destination GitHub repository, publicly pullable GHCR image, AWS account/region/subnet/reviewer CIDR, state bucket, authenticated AWS access and GitHub OIDC role/repository variables. Hosted CI, image vulnerability scanning, AWS plan/apply and AWS rollback remain unverified. The workflow must be at the root of the destination repository; this assessment is currently a subdirectory of an older repository.

## Update — 2026-12-19 night (Asia/Dhaka)

Hosted CI/CD is now verified; the AWS target is not, for the reason stated plainly below.

- **GHCR image is public and anonymously pullable.** An unauthenticated token request plus manifest request for `ghcr.io/nazmusshakib878/devops-engineer-assessment:1.0.0` returned HTTP 200. Tags present: `1.0.0`, `sha-c29db7d406f181bcf31e711f2a9381e58f54103f`, `sha-35e2c93c902a342a2e0ecdddf074ac6135380f16`, `sha-9955501a35febe8a3f67b5da779c13060cbce182`.
- **Hosted pipeline run succeeded end to end.** GitHub Actions run 50364977532 (commit `9955501`, push to `main`): `verify` passed (lint, tests, ShellCheck, Terraform fmt/init/validate, hadolint, Trivy critical scan) and `release` passed (multi-arch build and GHCR publish of the `sha-9955501...` tag). The OIDC and SSM deploy steps were skipped and the "AWS deployment skipped" notice step ran, because the repository variables `AWS_ROLE_ARN`, `AWS_REGION` and `EC2_INSTANCE_ID` are not set. The workflow no longer fails when AWS is not configured; setting the three variables enables the same workflow's OIDC + SSM EC2 deploy with no code change.
- **AWS deployment was not executed.** The author has no AWS account and no payment card, so no OIDC provider, IAM role, Terraform apply, EC2 instance, SSM command or CloudWatch log stream was created. The Terraform configuration, user-data deploy script (pull → replace container → `/health` check → automatic rollback to the previous image on failure) and the workflow's OIDC/SSM steps are in the repository and validated (`terraform validate`, ShellCheck, hosted CI), but they have not run against a real AWS account. This is a stated limitation, not a completed step.
- **Substitute public deployment (Render free tier, from the GHCR image).** To prove the published image runs as a real public service, `ghcr.io/nazmusshakib878/devops-engineer-assessment:1.0.0` was deployed to Render (free instance, no card) at https://devops-assessment-rbqy.onrender.com with health check path `/health`. `GET /health` returned 200 `{"status":"ok"}` and `GET /` returned version `1.0.0`; Render logs show the service live and JSON request logs with status 200. Caveat: the free instance spins down when idle, so the first request after inactivity can take ~50 seconds.
- **Rollback test on the substitute deployment.** The service image was changed to the previous tag `sha-c29db7d406f181bcf31e711f2a9381e58f54103f` (deploy succeeded 2026-12-19 12:54:37 +06, `/health` 200), then rolled forward to `sha-35e2c93c902a342a2e0ecdddf074ac6135380f16` (deploy succeeded 12:55:30 +06, `/health` 200 again). Note: `sha-c29db7d...` resolved to the same image digest as the `1.0.0` tag, so the rollback leg redeployed identical bits; the roll-forward leg deployed a different digest. This demonstrates image-tag rollback/roll-forward mechanics on the substitute host; it is not an AWS/SSM rollback.
- **HPA autoscaling verified in CI.** The `k8s-hpa-test` workflow (GitHub Actions run 50368797908, commit `db07519`) created a kind cluster, installed Metrics Server (with `--kubelet-insecure-tls` for kind), deployed the app and HPA from `k8s/`, confirmed CPU metrics were available, generated load with hey (50 concurrent connections for 240s against the Service), and the HPA scaled the deployment above its 2-replica baseline (the workflow fails if it does not). This replaces the earlier local observation where HPA CPU metrics were `<unknown>` without Metrics Server. The test is reproducible from the Actions tab via workflow dispatch.
- **Still unverified:** AWS plan/apply and EC2/SSM/CloudWatch behaviour only (no AWS account, above). No secret or credential is committed in this repository; the AWS path uses OIDC short-lived credentials and repository variables only.
