# Bandhan QACoE demo setup

Three environments, each in its own resource group. Create **dev** first. Qa and prod use the same steps when you need them.

| | dev | qa | prod |
|---|---|---|---|
| Resource group | `BandhanQACoE-DEV` | `BandhanQACoE-QA` | `BandhanQACoE-PROD` |
| Storage account | `bandhanqacoedevst` | `bandhanqacoeqast` | `bandhanqacoeprodst` |
| Registry | `bandhanqacoedevacr` | `bandhanqacoeqaacr` | `bandhanqacoeprodacr` |
| AKS and Key Vault | `BandhanQACoE-DEV` | `BandhanQACoE-QA` | `BandhanQACoE-PROD` |

Storage and registry names cannot contain a hyphen. If a name is already taken, change it in that environment's bootstrap `main.tf` and in `backend.hcl` for bootstrap, `infra/envs`, and `infra/apps`.

## Before the first apply

1. Use a pay-as-you-go subscription where you can grant access.
2. Register `Microsoft.ContainerService`, `Microsoft.ContainerRegistry`, `Microsoft.KeyVault`, `Microsoft.Network`, `Microsoft.Storage`, and `Microsoft.Compute`.
3. In Central India, confirm quota for 2 vCPUs in the BS family for each cluster you will leave running.
4. In Azure DevOps, use the free plan: Repos, Boards, Pipelines, and one Microsoft-hosted job.
5. Create an app registration and a federated credential for each pipeline. Grant that app `Contributor` and `User Access Administrator` on the subscription. After bootstrap, also grant `Storage Blob Data Contributor` on each storage account the pipeline will use.
6. Create service connection `BandhanQACoE` (Azure Resource Manager, workload identity federation, subscription scope).
7. Create environments `BandhanQACoE-DEV`, `BandhanQACoE-QA`, `BandhanQACoE-PROD`, and `BandhanQACoE-DESTROY`. Qa needs one reviewer. Prod and destroy need two, and the person who queued the run cannot approve.
8. Create the three pipelines from `azure-pipelines/infra.yml`, `azure-pipelines/app-deploy.yml`, and `azure-pipelines/infra-destroy.yml`. Allow YAML from this repository only.
9. On `main`, require a pull request, and require the infra plan for changes under `infra/**`.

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

## App pipeline

`BandhanQACoE-app` builds the .NET image. On `main` it pushes `bandhan-qacoe-api:$(Build.BuildId)` to that environment's registry and applies `infra/apps/<env>`. That apply creates the namespace, Postgres, and the API. The pipeline then calls `/health` and stores the result in the `evidence` container.

The page and the API are the same image. After a deploy:

```bash
kubectl -n bandhan-qacoe port-forward svc/bandhan-qacoe-api 8080:80
```

Open `http://localhost:8080`.

## Destroy

Run `BandhanQACoE-destroy` by hand. Set `confirm` to exactly one of:

- `destroy-BandhanQACoE-DEV`
- `destroy-BandhanQACoE-QA`
- `destroy-BandhanQACoE-PROD`
- `destroy-BandhanQACoE-ALL`

The pipeline prints a destroy plan, removes the app and the cluster, purges the soft-deleted Key Vault, and deletes that resource group, including its storage account and registry. `all` removes prod, then qa, then dev.

A node keeps billing until this pipeline deletes its resource group.

## OpenAI

Leave `enable_openai = false`. Set it to `true` in that environment's `terraform.tfvars` only for a session that calls the model. Tokens are billed when the model is called. Confirm `gpt-4o-mini` quota in Central India before that apply.

## If the 4 GB node cannot schedule the pods

Change `vm_size` in that environment's `terraform.tfvars` to `Standard_B2ms` and apply again.
