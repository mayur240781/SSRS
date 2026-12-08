set -euo pipefail
export TF_IN_AUTOMATION=1
export ARM_CLIENT_ID="$servicePrincipalId"
export ARM_TENANT_ID="$tenantId"
export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
if [ -n "${idToken:-}" ]; then
  export ARM_USE_OIDC=true
  export ARM_OIDC_TOKEN="$idToken"
else
  export ARM_CLIENT_SECRET="$servicePrincipalKey"
fi
