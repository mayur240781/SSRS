# Bandhan QACoE demo setup

Three environments, each in its own resource group. Create **dev** first. Qa and prod use the same steps when you need them.

| | dev | qa | prod |
|---|---|---|---|
| Resource group | `BandhanQACoE-DEV` | `BandhanQACoE-QA` | `BandhanQACoE-PROD` |
| Storage account | `bandhanqacoedevst` | `bandhanqacoeqast` | `bandhanqacoeprodst` |
| Registry | `bandhanqacoedevacr` | `bandhanqacoeqaacr` | `bandhanqacoeprodacr` |
| AKS, Key Vault, Service Bus, Log Analytics | `BandhanQACoE-DEV` | `BandhanQACoE-QA` | `BandhanQACoE-PROD` |

Storage and registry names cannot contain a hyphen. If a name is already taken, change it in that environment's bootstrap `main.tf` and in `backend.hcl` for bootstrap and `infra/envs`.

## How a change reaches the cluster

- **Infrastructure** (`infra/**`): the `infra` workflow plans, waits for approval, then applies. Terraform creates AKS, the Flux extension, and the Flux configuration that watches this repository.
- **Platform add-ons** (`gitops/infrastructure`): Flux installs Traefik from its Helm repository in every environment.
- **App** (`app/**`, `charts/**`): the `app` workflow builds the image and packages chart `1.0.<run number>`. After the environment approval it pushes both to that environment's ACR. Flux sees the new chart within a minute and upgrades the release. The workflow waits until `/api/info` reports the new version, then stores the `/health` result in the `evidence` container.

Flux reads `gitops/apps/<env>` from `main`. Environment-specific values (registry, Key Vault, Service Bus, identity client ID, Application Insights connection string) are substituted by the Flux configuration that Terraform creates. Nothing in git holds a secret.

To roll back an environment, pin its chart version in `gitops/apps/<env>/kustomization.yaml` and merge:

```yaml
patches:
  - target:
      kind: HelmRelease
      name: bandhan-qacoe
    patch: |
      - op: replace
        path: /spec/chart/spec/version
        value: "1.0.1234"
```

Remove the patch to return to the newest version.

## Identities and roles

| Identity | Type | Roles | Used for |
|---|---|---|---|
| AKS control plane | System-assigned | Network Contributor on the private subnet | Load balancer and public IP for Traefik |
| AKS nodes (kubelet) | Managed by AKS | AcrPull on the environment's ACR | Pulling the app image |
| `BandhanQACoE-<ENV>-app` | User-assigned, federated to service account `bandhan-qacoe/bandhan-qacoe` | Key Vault Secrets User, Azure Service Bus Data Sender and Receiver on the queue, Monitoring Metrics Publisher on Application Insights | Postgres password from Key Vault, publishing and consuming events, sending telemetry |
| `BandhanQACoE-<ENV>-flux` | User-assigned, federated to `flux-system/source-controller` | AcrPull on the environment's ACR | Pulling the Helm chart |
| `BandhanQACoE-github` app registration | Federated to GitHub Actions in this repository | See below | Terraform, image and chart push, evidence upload |

Workload identity federation works only with user-assigned identities, so the app and Flux each have one. Everything else uses system identities. Key Vault, Service Bus, and Application Insights have local keys turned off, so access is only through these roles.

AKS uses Entra ID with Azure RBAC, and local accounts are disabled. To use `kubectl`, a person needs `Azure Kubernetes Service Cluster User Role` plus `Azure Kubernetes Service RBAC Reader` (or `RBAC Cluster Admin`) on the cluster. Then run `az aks get-credentials` and `kubelogin convert-kubeconfig -l azurecli`. For the portal views, grant `Log Analytics Reader` and `Monitoring Reader` on the resource group.

## Before the first apply

1. Use a pay-as-you-go subscription where you can grant access.
2. Register `Microsoft.ContainerService`, `Microsoft.ContainerRegistry`, `Microsoft.KeyVault`, `Microsoft.Network`, `Microsoft.Storage`, `Microsoft.Compute`, `Microsoft.ManagedIdentity`, `Microsoft.KubernetesConfiguration`, `Microsoft.ServiceBus`, `Microsoft.OperationalInsights`, `Microsoft.Insights`, `Microsoft.Monitor`, and `Microsoft.AlertsManagement`.
3. In Central India, confirm quota for 2 vCPUs in the DSv5 family for each cluster you will leave running.
4. Set `alert_emails` in each environment's `terraform.tfvars` to the on-call addresses and the Teams channel's email address (in Teams: channel, Get email address).

## Create resources first (your user login, no app registration)

You can build the whole environment from Cloud Shell or a laptop before GitHub Actions is wired up. Your `az login` is enough; skip the Entra app and `AZURE_CLIENT_ID` until you want automated deploys.

```bash
az account set --subscription ec8baed6-70d3-49d0-8917-5523de70e65b
git clone https://github.com/akshay-patil8/bandhanbank-qacoe.git
cd bandhanbank-qacoe
# optional: set alert_emails in infra/envs/dev/terraform.tfvars

cd infra/bootstrap/dev
printf 'terraform {\n  backend "local" {}\n}\n' > override.tf
terraform init
terraform apply
rm override.tf
terraform init -migrate-state -force-copy -backend-config=backend.hcl

cd ../../envs/dev
terraform init -backend-config=backend.hcl
terraform apply -var-file=terraform.tfvars
```

Until repository variable `ENABLE_AZURE_DEPLOY` is set to `true`, GitHub Actions only builds and checks format. It will not call `azure/login`, so missing secrets do not fail the run.

## GitHub Actions setup

The workflows sign in to Azure with OpenID Connect, so no client secret is stored in GitHub. After the three secrets and the Entra app exist, set repository variable **`ENABLE_AZURE_DEPLOY`** = `true` (Settings → Secrets and variables → Actions → Variables).

1. Create the app registration and its federated credentials. From a machine where you are signed in with `az` (needs permission to create app registrations and assign roles):

   ```bash
   ./scripts/setup-github-oidc.sh akshay-patil8/bandhanbank-qacoe
   ```

   That creates app registration `BandhanQACoE-github`, six federated credentials (pull requests, `main`, and the `dev`, `qa`, `prod`, and `destroy` environments), and assigns Contributor plus User Access Administrator on the subscription. The script prints the three secret values. Terraform needs User Access Administrator to create the managed-identity role assignments. Contributor already allows pushing to ACR and reading logs and metrics for the validation workflow.
2. In GitHub, open Settings, Secrets and variables, Actions, and add repository secrets `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, and `AZURE_SUBSCRIPTION_ID` with the values printed above.
3. In Settings, Environments, create `dev`, `qa`, `prod`, and `destroy`. Add required reviewers to `qa`, `prod`, and `destroy`, and turn on "Prevent self-review" for `prod` and `destroy`. GitHub needs only one of the listed reviewers to approve. Under Deployment branches, allow only `main`.
4. In Settings, Actions, General, allow GitHub Actions and keep "Require approval for all outside collaborators" for fork pull requests.
5. In Settings, Branches (or Rules), protect `main`: require a pull request, and require the `plan` status check. Changes under `gitops/**` reach every environment as soon as they merge, so review them like infrastructure.
6. After you bootstrap an environment (next section), let the workflows read and write its state and evidence:

   ```bash
   az role assignment create --assignee "$app_id" --role "Storage Blob Data Contributor" \
     --scope "$(az storage account show -n bandhanqacoedevst --query id -o tsv)"
   ```

| Workflow | Runs on | What it does |
|---|---|---|
| `infra` | Pull request under `infra/**` (dev plan); manual run with environment and `plan` or `apply` | `terraform fmt`, `validate`, and `plan`. `apply` runs the saved plan after the environment approval, from `main` only. |
| `app` | Pull request (build only); push to `main` (releases to dev); manual run (choose the environment) | Builds the image and chart, then after approval pushes both to ACR and waits for Flux. |
| `obs-validation` | Manual | Runs OBS-001 to OBS-012 and uploads the evidence. |
| `destroy` | Manual, with a typed confirmation | Destroys one environment, or all three. |

## Bootstrap one environment

From `infra/bootstrap/dev` (use `qa` or `prod` when you are ready for that environment):

```bash
printf 'terraform {\n  backend "local" {}\n}\n' > override.tf
terraform init
terraform apply
rm override.tf
terraform init -migrate-state -force-copy -backend-config=backend.hcl
```

The storage account does not exist yet, so the first apply keeps state on your machine through the temporary `override.tf` (git ignores it). After you remove it, the last command moves that state into container `tfstate`, blob `bootstrap.tfstate`.

## Infra workflow

`infra` plans dev on a pull request. To change an environment, open Actions, `infra`, Run workflow on `main`, and choose the environment and `apply`. The `apply` job waits for the environment approval, then applies the plan from the same run.

After the first apply, Flux installs Traefik within a few minutes. Until the first app release, `gitops/apps/<env>` reports that no chart exists in ACR; that clears when the `app` workflow pushes one.

## App workflow

`app` builds the image and chart on every run. A push to `main` releases to dev; for qa or prod, run it by hand and choose the environment. The page and the API are the same image. Open `http://<traefik ip>`; the workflow log prints the address. To find it yourself:

```bash
az network public-ip list -g BandhanQACoE-DEV-nodes \
  --query "[?tags.\"k8s-azure-service\"=='traefik/traefik'].ipAddress" -o tsv
```

## Observability

Each environment has:

- **Logs (ST-068):** Container Insights sends container logs, Kubernetes events, and pod and node inventory to Log Analytics. The app writes JSON logs that carry the trace ID, and every response returns it in `X-Correlation-ID`.
- **Monitoring (ST-069):** Managed Prometheus and AKS platform metrics. Alerts go to action group `BandhanQACoE-<ENV>-oncall`:
  - Sev 1: API failure rate above 5% over 5 minutes.
  - Sev 2: a pod in `bandhan-qacoe` restarted, or a message was dead-lettered.
  - Sev 3: node CPU above 80% for 15 minutes. Azure metric alerts have no 10-minute window.
- **APM (ST-070):** Application Insights through OpenTelemetry. Requests, dependencies, exceptions, and logs from the API (`bandhan-qacoe-api`) and the consumer (`bandhan-qacoe-consumer`) share one operation ID across Service Bus.
- **Events (ST-071):** Service Bus Basic queue `customer-events` with 3 delivery attempts before dead-lettering. The subscription's Activity Log goes to the same workspace, so changes to queues and alert rules show the caller.

Workbook **BandhanQACoE-<ENV> observability evidence** in the resource group has one section per requirement and a correlation ID search.

To keep costs low, Log Analytics keeps data for 30 days and stops ingesting after 0.15 GB a day. The deck asks for 180 days; set `retention_in_days` in the observability module for the bank's subscription. Teams notifications use the channel's email address instead of a Logic App.

### Test endpoints

| Endpoint | Scenario |
|---|---|
| `GET /api/test/log` | Information log (OBS-001) |
| `GET /api/test/error` | Error log, exception, and a failed request (OBS-002, OBS-008, alert for OBS-005) |
| `GET /api/test/slow?ms=3000` | Slow request, capped at 10 seconds (OBS-009) |
| `POST /api/events` with `{"customerId":"c1","simulateFailure":false}` | Event published and consumed (OBS-010) |
| `POST /api/events` with `"simulateFailure":true` | Consumer fails, retries, then dead-letters (OBS-011, OBS-012) |

### Validation workflow

Run `obs-validation` by hand after an app release. It calls the endpoints above, waits up to 15 minutes for the data to arrive, and records PASS or FAIL for OBS-001 to OBS-012. The results table and the raw query output are uploaded to `evidence/observability/<env>/<run id>/` and attached to the run as an artifact. The run summary shows the results table.

Two items need a person: attach the alert email and the Teams message to OBS-005, and capture the dead-letter reason (`MaxDeliveryCountExceeded`) from Service Bus Explorer for OBS-012.

## Destroy

Run `destroy` by hand. Set `confirm` to exactly one of:

- `destroy-BandhanQACoE-DEV`
- `destroy-BandhanQACoE-QA`
- `destroy-BandhanQACoE-PROD`
- `destroy-BandhanQACoE-ALL`

The workflow waits for the `destroy` environment approval, prints a destroy plan, removes the cluster with Flux and everything it deployed, purges the soft-deleted Key Vault, and deletes that resource group, including its storage account, registry, and Log Analytics data. `all` removes prod, then qa, then dev.

A node keeps billing until this workflow deletes its resource group.

## OpenAI

Leave `enable_openai = false`. Set it to `true` in that environment's `terraform.tfvars` only for a session that calls the model. Tokens are billed when the model is called. Confirm `gpt-4o-mini` quota in Central India before that apply.

## Azure DevOps (optional)

`azure-pipelines/` has the same four pipelines for Azure DevOps and calls the same scripts in `scripts/`. To use it, create service connection `BandhanQACoE` (workload identity federation) for an app registration with the roles above, and environments `BandhanQACoE-DEV`, `BandhanQACoE-QA`, `BandhanQACoE-PROD`, and `BandhanQACoE-DESTROY`. Release each environment from one system only: chart versions come from each system's own run counter, and Flux always installs the highest version.
