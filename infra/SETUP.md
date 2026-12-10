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

- **Infrastructure** (`infra/**`): the infra pipeline plans, waits for approval, then applies. Terraform creates AKS, the Flux extension, and the Flux configuration that watches this repository.
- **Platform add-ons** (`gitops/infrastructure`): Flux installs Traefik from its Helm repository in every environment.
- **App** (`app/**`, `charts/**`): the app pipeline builds the image and packages chart `1.0.<build id>`. After the environment approval it pushes both to that environment's ACR. Flux sees the new chart within a minute and upgrades the release. The pipeline waits until `/api/info` reports the new version, then stores the `/health` result in the `evidence` container.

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
| Pipeline app registration | Federated to the service connection | See below | Terraform, image and chart push, evidence upload |

Workload identity federation works only with user-assigned identities, so the app and Flux each have one. Everything else uses system identities. Key Vault, Service Bus, and Application Insights have local keys turned off, so access is only through these roles.

AKS uses Entra ID with Azure RBAC, and local accounts are disabled. To use `kubectl`, a person needs `Azure Kubernetes Service Cluster User Role` plus `Azure Kubernetes Service RBAC Reader` (or `RBAC Cluster Admin`) on the cluster. Then run `az aks get-credentials` and `kubelogin convert-kubeconfig -l azurecli`. For the portal views, grant `Log Analytics Reader` and `Monitoring Reader` on the resource group.

## Before the first apply

1. Use a pay-as-you-go subscription where you can grant access.
2. Register `Microsoft.ContainerService`, `Microsoft.ContainerRegistry`, `Microsoft.KeyVault`, `Microsoft.Network`, `Microsoft.Storage`, `Microsoft.Compute`, `Microsoft.ManagedIdentity`, `Microsoft.KubernetesConfiguration`, `Microsoft.ServiceBus`, `Microsoft.OperationalInsights`, `Microsoft.Insights`, `Microsoft.Monitor`, and `Microsoft.AlertsManagement`.
3. In Central India, confirm quota for 2 vCPUs in the DSv5 family for each cluster you will leave running.
4. In Azure DevOps, use the free plan: Repos, Boards, Pipelines, and one Microsoft-hosted job.
5. Create an app registration and a federated credential for each pipeline. Grant that app `Contributor` and `User Access Administrator` on the subscription; Terraform needs the second to create the role assignments above. After bootstrap, also grant `Storage Blob Data Contributor` on each storage account the pipeline will use. `Contributor` already allows pushing to ACR and reading logs and metrics for the validation pipeline.
6. Create service connection `BandhanQACoE` (Azure Resource Manager, workload identity federation, subscription scope).
7. Create environments `BandhanQACoE-DEV`, `BandhanQACoE-QA`, `BandhanQACoE-PROD`, and `BandhanQACoE-DESTROY`. Qa needs one reviewer. Prod and destroy need two, and the person who queued the run cannot approve.
8. Create the four pipelines from `azure-pipelines/infra.yml`, `azure-pipelines/app-deploy.yml`, `azure-pipelines/obs-validation.yml`, and `azure-pipelines/infra-destroy.yml`. Allow YAML from this repository only.
9. On `main`, require a pull request, and require the infra plan for changes under `infra/**`. Changes under `gitops/**` reach every environment as soon as they merge, so review them like infrastructure.
10. Set `alert_emails` in each environment's `terraform.tfvars` to the on-call addresses and the Teams channel's email address (in Teams: channel, Get email address).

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

## Infra pipeline

`BandhanQACoE-infra` plans on a pull request. On `main`, choose `action = apply`. The release stage applies the saved plan after the environment approval.

After the first apply, Flux installs Traefik within a few minutes. Until the first app release, `gitops/apps/<env>` reports that no chart exists in ACR; that clears when the app pipeline pushes one.

## App pipeline

`BandhanQACoE-app` builds the image and chart on every run, and on `main` releases them to the chosen environment after approval. The page and the API are the same image. Open `http://<traefik ip>`; the pipeline log prints the address. To find it yourself:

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

### Validation pipeline

Run `BandhanQACoE-obs-validation` by hand after an app release. It calls the endpoints above, waits up to 15 minutes for the data to arrive, and records PASS or FAIL for OBS-001 to OBS-012. The results table and the raw query output are uploaded to `evidence/observability/<env>/<run id>/` and published as a pipeline artifact.

Two items need a person: attach the alert email and the Teams message to OBS-005, and capture the dead-letter reason (`MaxDeliveryCountExceeded`) from Service Bus Explorer for OBS-012.

## Destroy

Run `BandhanQACoE-destroy` by hand. Set `confirm` to exactly one of:

- `destroy-BandhanQACoE-DEV`
- `destroy-BandhanQACoE-QA`
- `destroy-BandhanQACoE-PROD`
- `destroy-BandhanQACoE-ALL`

The pipeline prints a destroy plan, removes the cluster with Flux and everything it deployed, purges the soft-deleted Key Vault, and deletes that resource group, including its storage account, registry, and Log Analytics data. `all` removes prod, then qa, then dev.

A node keeps billing until this pipeline deletes its resource group.

## OpenAI

Leave `enable_openai = false`. Set it to `true` in that environment's `terraform.tfvars` only for a session that calls the model. Tokens are billed when the model is called. Confirm `gpt-4o-mini` quota in Central India before that apply.
