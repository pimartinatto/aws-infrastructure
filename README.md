# terraform-localstack-lab

## TL;DR

A free DevOps platform that runs entirely on a PC. Terraform builds AWS resources in LocalStack and a Kubernetes cluster in Docker, GitHub Actions gates every pull request with 5 checks, and Argo CD deploys the app and monitoring from Git.

Infrastructure as code that runs entirely on a laptop, for free. Terraform builds AWS resources inside [LocalStack](https://www.localstack.cloud/) (an AWS emulator running in Docker), and GitHub Actions plans, applies and tests every change in a throwaway copy of LocalStack before it reaches `main`.

A second part runs a local Kubernetes cluster ([kind](https://kind.sigs.k8s.io/)), also created with Terraform, where [Argo CD](https://argo-cd.readthedocs.io/) deploys a Helm chart and a monitoring stack straight from this repo (GitOps).

Nothing here is deployed to real AWS and nothing costs money. The goal is a safe place to practise and show a real engineering workflow: modules, environments, remote state, pull requests, automated checks and secret scanning.

![All four CI checks passing](docs/images/ci-green-run.png)

## How it works

```mermaid
flowchart LR
    dev[Developer] -->|git push / pull request| gh[GitHub]
    gh --> ci[GitHub Actions]
    ci --> scan[gitleaks: secret scan]
    ci --> plan[fmt, validate, plan]
    plan --> test[apply and test: dev, prod-like]
    plan --> lsci[(LocalStack in the CI runner)]
    test --> lsci
    dev -->|lstk terraform apply| lslocal[(LocalStack in Docker on the PC)]
    lslocal --- state[(Remote state in S3 on LocalStack)]
```

- **Locally**, `lstk` starts LocalStack and runs Terraform against it. The resources and the Terraform state live in a Docker container and disappear when it is reset.
- **In CI**, every pull request starts a temporary LocalStack inside the GitHub runner. The pipeline plans the change, applies it for two environments, checks that the resources really exist, then throws everything away.
- **Before every commit**, a pre-commit hook runs [gitleaks](https://github.com/gitleaks/gitleaks) to block secrets. CI repeats the scan over the full history.

## What gets built

A reusable module, `app-storage`, creates for each environment:

- an S3 bucket (`devops-lab-<env>-data`) with versioning on and public access blocked
- a DynamoDB table (`devops-lab-<env>-items`) with on-demand billing

Two environments use the same module: `dev` and `prod-like`, selected with a variable file in `terraform/envs/`.

Terraform state is kept remotely in an S3 bucket on LocalStack, using S3's native lock file to prevent two runs from writing at once.

## What is in the repo

| Path | Purpose |
|---|---|
| `terraform/` | Root configuration, remote-state backend and variables |
| `terraform/modules/app-storage/` | Reusable module: S3 bucket and DynamoDB table |
| `terraform/envs/` | Per-environment variable files (`dev`, `prod-like`) |
| `terraform-kind/` | Terraform for the Kubernetes side: kind cluster, Argo CD (Helm) and the root Application |
| `helm/demo-app/` | Helm chart for the demo web app (nginx), with a `values.schema.json` that validates `values.yaml` |
| `argocd/demo-app.yaml` | Argo CD Application: deploy `helm/demo-app` from `main` (created by the root app) |
| `argocd/monitoring.yaml` | Argo CD Application: install Prometheus and Grafana (`kube-prometheus-stack`) (created by the root app) |
| `.github/workflows/terraform.yml` | CI: secret scan, `fmt`, `validate`, `plan`, apply-and-test |
| `.github/dependabot.yml` | Weekly updates for the GitHub Actions versions |
| `.pre-commit-config.yaml` | Local gitleaks hook |
| `docker-compose.yml` | Alternative way to start LocalStack without `lstk` |
| `.env.example` | Template for the LocalStack auth token (copy to `.env`) |

## Run it locally

### Requirements

- Docker (Docker Desktop, or Docker Engine in WSL2)
- Terraform 1.10 or newer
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

# 2. Create the resources for one environment
cd terraform
lstk terraform init
lstk terraform workspace new dev          # once per environment
lstk terraform plan -var-file=envs/dev.tfvars
lstk terraform apply -var-file=envs/dev.tfvars

# 3. Check the result
lstk aws s3 ls
lstk aws dynamodb list-tables

# 4. Tear it down
lstk terraform destroy -var-file=envs/dev.tfvars
```

On Windows PowerShell, put quotes around the variable-file argument, for example `"-var-file=envs/dev.tfvars"`. Otherwise PowerShell splits it at the dot.

To use the compose file instead of `lstk` for starting LocalStack, copy `.env.example` to `.env`, add your token, and run `docker compose up -d`.

### Enable the secret-scan hook

```bash
pre-commit install
```

## CI pipeline

The workflow in `.github/workflows/terraform.yml` runs on every pull request and every push to `main`:

1. **secret-scan** scans the full Git history with gitleaks.
2. **helm-lint** runs `helm lint` and `helm template` on the Helm chart. The chart's `values.schema.json` makes this fail on wrong value types, for example a replica count that is not a number.
3. **terraform-kind** checks the Kubernetes-side Terraform in `terraform-kind/` with `terraform fmt -check`, `init -backend=false` and `validate`.
4. **plan** checks formatting (`terraform fmt`), starts LocalStack, runs `terraform init`, `validate` and `plan`.
5. **apply-test** runs once for `dev` and once for `prod-like`, in parallel. It applies the stack in a fresh LocalStack, then checks that the bucket exists, that versioning is enabled and that the DynamoDB table exists.

The jobs need a repository secret named `LOCALSTACK_AUTH_TOKEN` (a LocalStack CI Auth Token). Dependabot pull requests read secrets from a separate store, so the same token must also be added as a Dependabot secret.

### Proof that it works

The apply-and-test job, with its three checks on the created resources:

![The apply-test job for dev: apply, then checks for the bucket, versioning and the table](docs/images/ci-apply-test-job.png)

The same stack created locally. Both environments have their own bucket, plus the bucket that holds the remote Terraform state:

![lstk aws s3 ls showing the dev, prod-like and tfstate buckets](docs/images/local-s3-buckets.png)

And one DynamoDB table per environment:

![lstk aws dynamodb list-tables showing the dev and prod-like tables](docs/images/local-dynamodb-tables.png)

## GitOps with Argo CD

A local Kubernetes cluster (kind) runs Argo CD, which watches this repository and deploys the Helm chart in `helm/demo-app/`. Git is the source of truth: merge a change to `main` and the cluster updates itself, with no `kubectl` or `helm` commands.

```mermaid
flowchart LR
    dev[Developer] -->|pull request| main[main branch]
    main -->|polled about every 3 min| argo[Argo CD in kind]
    argo -->|sync| pods[demo-app pods]
```

The Application in `argocd/demo-app.yaml` turns on automated sync with `prune` and `selfHeal`, so the cluster is kept equal to what Git says.

### Rebuild everything with one command

`terraform-kind/` creates the kind cluster, installs Argo CD with Helm and adds one "root" Application that watches the `argocd/` folder of this repository. Every Application file in that folder (`demo-app.yaml`, `monitoring.yaml`) is then created from Git. To add an app, add a file to `argocd/` and merge it.

This part needs Docker, Terraform and kubectl. It uses plain `terraform`, not `lstk terraform`, because nothing in it touches LocalStack.

```bash
cd terraform-kind
terraform init

# First run on a new machine: create the cluster, then everything else
terraform apply -target=kind_cluster.lab
terraform apply

# Open the UI at https://localhost:8081 (user: admin)
kubectl port-forward svc/argocd-server -n argocd 8081:443

# Remove it all
terraform destroy
```

After a `terraform destroy` and a fresh `terraform apply`, the cluster, Argo CD and all three Applications came back with no other command:

![Argo CD showing the root, demo-app and monitoring applications, all Healthy and Synced](docs/images/argocd-three-apps.png)

The first admin password is in the `argocd-initial-admin-secret` secret in the `argocd` namespace. On PowerShell, decode it with `[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(...))`, because `base64 -d` does not exist there.

### Proof that it works

After the chart was merged, Argo CD created the app on its own. The chart asks for 2 replicas, and the app is Healthy and Synced:

![Argo CD showing demo-app Healthy and Synced with 2 pods](docs/images/argocd-synced-2-pods.png)

Then a pull request changed `replicaCount` from 2 to 3 in `helm/demo-app/values.yaml`. Nobody ran a command after the merge, and Argo CD added the third pod:

![Argo CD showing demo-app Healthy and Synced with 3 pods after the scale-to-3 pull request](docs/images/argocd-synced-3-pods.png)

## Monitoring with Prometheus and Grafana

Prometheus and Grafana are installed the same way as the app: an Argo CD Application (`argocd/monitoring.yaml`) points at the public `kube-prometheus-stack` Helm chart, pinned to a fixed version. Settings that suit a kind cluster are set inline in that file: the control-plane scrapers kind does not expose are off, Alertmanager is off, and metrics are kept for 2 days.

```bash
kubectl apply -f argocd/monitoring.yaml
kubectl get pods -n monitoring

# Open Grafana at http://localhost:3000 (user: admin)
kubectl port-forward svc/monitoring-grafana -n monitoring 3000:80
```

The password is generated by the chart. Read it from the `monitoring-grafana` secret in the `monitoring` namespace and never commit it. Grafana is only reachable through the port-forward, so it is not exposed outside the PC.

The dashboard below is *Kubernetes / Compute Resources / Namespace (Pods)* for the `demo` namespace. The `demo-app` chart sets CPU and memory `requests` and `limits` in `values.yaml`, so the top tiles show how much of them the pods use. The table at the bottom already lists a new pod, because the screenshot was taken while Argo CD was rolling out that change:

![Grafana dashboard for the demo namespace: CPU and memory use of the demo-app pods against their requests and limits](docs/images/grafana-demo-namespace.png)

## Security notes

- `.env`, Terraform state files, the `.terraform/` folder and generated `*_override.tf` files are ignored by Git.
- The auth token is never committed: locally it lives in `.env` or in the `lstk` login, in CI it is a GitHub secret.
- Secrets are scanned twice: before each commit and again in CI.
- The S3 bucket created by the module blocks all public access.

## Roadmap

- [x] Terraform against LocalStack
- [x] CI with fmt, validate and plan
- [x] Secret scanning (pre-commit and CI)
- [x] Reusable module with two environments
- [x] Remote state with locking
- [x] Apply-and-test job in CI
- [x] Local Kubernetes with kind, Helm and Argo CD
- [x] Kind cluster and Argo CD created by Terraform
- [x] Monitoring with Prometheus and Grafana

## Limitations

LocalStack emulates AWS, so behaviour can differ from the real service, and some services need a paid LocalStack plan. The CI apply runs against a disposable LocalStack, so it proves that the code works, not that anything is deployed. Treat this repo as a learning and portfolio environment, not as proof that a design works in production.
