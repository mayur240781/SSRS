#!/usr/bin/env bash
set -euo pipefail

environment="${1:?environment is required}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

case "$environment" in
  dev)
    resource_group="BandhanQACoE-DEV"
    cluster="BandhanQACoE-DEV"
    node_group="BandhanQACoE-DEV-nodes"
    key_vault="BandhanQACoE-DEV"
    ;;
  qa)
    resource_group="BandhanQACoE-QA"
    cluster="BandhanQACoE-QA"
    node_group="BandhanQACoE-QA-nodes"
    key_vault="BandhanQACoE-QA"
    ;;
  prod)
    resource_group="BandhanQACoE-PROD"
    cluster="BandhanQACoE-PROD"
    node_group="BandhanQACoE-PROD-nodes"
    key_vault="BandhanQACoE-PROD"
    ;;
  *)
    echo "Unknown environment: $environment"
    exit 1
    ;;
esac

if ! az group exists --name "$resource_group" | grep -qi true; then
  echo "$resource_group is already gone."
  exit 0
fi

if az aks show --resource-group "$resource_group" --name "$cluster" >/dev/null 2>&1; then
  kube="${root}/kubeconfig-${environment}"
  az aks get-credentials \
    --resource-group "$resource_group" \
    --name "$cluster" \
    --admin \
    --overwrite-existing \
    --file "$kube"
  pushd "${root}/infra/apps/${environment}"
  terraform init -input=false -backend-config=backend.hcl
  terraform plan -destroy -input=false \
    -var-file=terraform.tfvars \
    -var "image_tag=destroy" \
    -var "kubeconfig_path=${kube}" \
    -out=destroy.tfplan
  terraform show -no-color destroy.tfplan
  terraform apply -input=false destroy.tfplan
  popd
fi

pushd "${root}/infra/envs/${environment}"
terraform init -input=false -backend-config=backend.hcl
terraform plan -destroy -input=false -var-file=terraform.tfvars -out=destroy.tfplan
terraform show -no-color destroy.tfplan
terraform apply -input=false destroy.tfplan
popd

echo "Checking for a soft-deleted Key Vault named ${key_vault}."
for _ in $(seq 1 18); do
  if az keyvault show-deleted --name "$key_vault" --query name -o tsv 2>/dev/null | grep -q "$key_vault"; then
    az keyvault purge --name "$key_vault"
    break
  fi
  if ! az keyvault show --name "$key_vault" >/dev/null 2>&1; then
    sleep 10
    continue
  fi
  echo "Key Vault ${key_vault} is still active after destroy."
  exit 1
done

if az group exists --name "$node_group" | grep -qi true; then
  az group delete --name "$node_group" --yes
fi

az group delete --name "$resource_group" --yes
echo "Removed ${resource_group}."
