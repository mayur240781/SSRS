#!/usr/bin/env bash
# Creates the Entra app registration and federated credentials for GitHub Actions.
# Run this on a machine where you are signed in with az (Contributor + Application Administrator).
set -euo pipefail

repo="${1:-akshay-patil8/bandhanbank-qacoe}"
app_name="${2:-BandhanQACoE-github}"

subscription_id="$(az account show --query id -o tsv)"
tenant_id="$(az account show --query tenantId -o tsv)"

echo "Subscription: ${subscription_id}"
echo "Tenant:       ${tenant_id}"
echo "Repo:         ${repo}"

existing="$(az ad app list --display-name "$app_name" --query "[0].appId" -o tsv)"
if [ -n "$existing" ]; then
  app_id="$existing"
  echo "Using existing app registration ${app_id}"
else
  app_id="$(az ad app create --display-name "$app_name" --query appId -o tsv)"
  az ad sp create --id "$app_id" >/dev/null
  echo "Created app registration ${app_id}"
fi

for subject in pull_request ref:refs/heads/main environment:dev environment:qa environment:prod environment:destroy; do
  name="github-${subject//[:\/]/-}"
  if az ad app federated-credential list --id "$app_id" --query "[?name=='${name}'].name" -o tsv | grep -q "$name"; then
    echo "Credential already exists: ${name}"
    continue
  fi
  az ad app federated-credential create --id "$app_id" --parameters "{
    \"name\": \"${name}\",
    \"issuer\": \"https://token.actions.githubusercontent.com\",
    \"subject\": \"repo:${repo}:${subject}\",
    \"audiences\": [\"api://AzureADTokenExchange\"]
  }" >/dev/null
  echo "Created credential: ${name}"
done

assign() {
  local role="$1" scope="$2"
  if az role assignment list --assignee "$app_id" --role "$role" --scope "$scope" --query "[0].id" -o tsv | grep -q .; then
    echo "Role already assigned: ${role}"
  else
    az role assignment create --assignee "$app_id" --role "$role" --scope "$scope" >/dev/null
    echo "Assigned role: ${role}"
  fi
}

assign Contributor "/subscriptions/${subscription_id}"
assign "User Access Administrator" "/subscriptions/${subscription_id}"

cat <<EOF

Add these as GitHub repository secrets (Settings → Secrets and variables → Actions):

  AZURE_CLIENT_ID=${app_id}
  AZURE_TENANT_ID=${tenant_id}
  AZURE_SUBSCRIPTION_ID=${subscription_id}

Then create GitHub environments: dev, qa, prod, destroy
(Settings → Environments). Restrict each to the main branch.
After bootstrap, also run:

  az role assignment create --assignee ${app_id} --role "Storage Blob Data Contributor" \\
    --scope "\$(az storage account show -n bandhanqacoedevst --query id -o tsv)"
EOF
