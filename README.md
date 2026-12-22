# aws-infrastructure

Infrastructure as code that runs entirely on a laptop, for free. Terraform builds AWS resources inside [LocalStack](https://www.localstack.cloud/) (an AWS emulator running in Docker), and GitHub Actions checks every change before it reaches `main`.

Nothing here is deployed to real AWS and nothing costs money. The goal is a safe place to practise and show a real engineering workflow: version control, code review, automated checks and secret scanning.

## How it works

```mermaid
flowchart LR
    dev[Developer] -->|git push / pull request| gh[GitHub]
    gh --> ci[GitHub Actions]
    ci --> scan[gitleaks: secret scan]
    ci --> plan[terraform fmt, validate, plan]
    plan --> lsci[(LocalStack in the CI runner)]
    dev -->|lstk terraform apply| lslocal[(LocalStack in Docker on the PC)]
```

- **Locally**, `lstk` starts LocalStack and runs Terraform against it. The resources live in a Docker container and disappear when it is reset.
- **In CI**, every pull request starts a temporary LocalStack inside the GitHub runner, runs `terraform plan` against it, then throws it away.
- **Before every commit**, a pre-commit hook runs [gitleaks](https://github.com/gitleaks/gitleaks) to block secrets. CI repeats the scan over the full history.

## What is in the repo

| Path | Purpose |
|---|---|
| `terraform/` | Terraform code. Currently one S3 bucket as a first demo. |
| `.github/workflows/terraform.yml` | CI: secret scan, `fmt`, `validate`, `plan` |
| `.github/dependabot.yml` | Weekly updates for the GitHub Actions versions |
| `.pre-commit-config.yaml` | Local gitleaks hook |
| `docker-compose.yml` | Alternative way to start LocalStack without `lstk` |
| `.env.example` | Template for the LocalStack auth token (copy to `.env`) |

## Run it locally

### Requirements

- Docker (Docker Desktop, or Docker Engine in WSL2)
- Terraform
- Git
- [`lstk`](https://docs.localstack.cloud/aws/developer-tools/running-localstack/lstk/), the LocalStack CLI (`npm install -g @localstack/lstk`)
- The AWS CLI
- A free LocalStack account
- [pre-commit](https://pre-commit.com/) (optional, for the secret-scan hook)

### Steps

```bash
# 1. Start LocalStack (logs in through the browser the first time)
lstk login
lstk start

# 2. Create the resources
cd terraform
lstk terraform init
lstk terraform plan
lstk terraform apply

# 3. Check the result
lstk aws s3 ls

# 4. Tear it down
lstk terraform destroy
```

To use the compose file instead of `lstk`, copy `.env.example` to `.env`, add your token, and run `docker compose up -d`.

### Enable the secret-scan hook

```bash
pre-commit install
```

## CI pipeline

The workflow in `.github/workflows/terraform.yml` runs on every pull request and every push to `main`:

1. **secret-scan** scans the full Git history with gitleaks.
2. **plan** checks formatting (`terraform fmt`), starts LocalStack, runs `terraform init`, `validate` and `plan`.

The `plan` job needs a repository secret named `LOCALSTACK_AUTH_TOKEN` (a LocalStack CI Auth Token). Dependabot pull requests read secrets from a separate store, so the same token must also be added as a Dependabot secret.

## Security notes

- `.env`, Terraform state (`*.tfstate`) and the `.terraform/` folder are ignored by Git.
- The auth token is never committed: locally it lives in `.env`, in CI it is a GitHub secret.
- Terraform state is local only. A real project would use a remote backend.

## Roadmap

- [x] Terraform against LocalStack
- [x] CI with fmt, validate and plan
- [x] Secret scanning (pre-commit and CI)
- [ ] Apply-and-test job in CI
- [ ] A larger example stack (modules, variables, outputs)
- [ ] Local Kubernetes with kind, Helm and Argo CD
- [ ] Monitoring with Prometheus and Grafana

## Limitations

LocalStack emulates AWS, so behaviour can differ from the real service, and some services need a paid LocalStack plan. Treat this repo as a learning and portfolio environment, not as proof that a design works in production.
