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
