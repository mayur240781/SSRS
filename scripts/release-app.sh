#!/usr/bin/env bash
# Pushes the image and chart to the environment's ACR, waits for Flux to serve that version, and stores the health result.
set -euo pipefail

environment="${1:?usage: release-app.sh dev|qa|prod <version> <chart.tgz>}"
version="${2:?version is required}"
chart="${3:?chart package is required}"
image_name="bandhan-qacoe-api"
acr="bandhanqacoe${environment}acr"
registry="${acr}.azurecr.io"
storage_account="bandhanqacoe${environment}st"
node_group="BandhanQACoE-${environment^^}-nodes"
health="${EVIDENCE_DIR:-$PWD}/health.txt"

# Push the image first: Flux installs the chart as soon as it appears.
az acr login --name "$acr"
docker tag "${image_name}:${version}" "${registry}/${image_name}:${version}"
docker push "${registry}/${image_name}:${version}"
az acr login --name "$acr" --expose-token --query accessToken -o tsv \
  | helm registry login "$registry" --username 00000000-0000-0000-0000-000000000000 --password-stdin
helm push "$chart" "oci://${registry}/helm"

ip="$(az network public-ip list \
  --resource-group "$node_group" \
  --query "[?tags.\"k8s-azure-service\"=='traefik/traefik'].ipAddress | [0]" -o tsv)"
if [ -z "$ip" ]; then
  echo "No public IP found for the Traefik service in ${node_group}." >&2
  exit 1
fi

echo "Waiting for Flux to roll out version ${version} at http://${ip}"
running=""
for _ in $(seq 1 60); do
  running="$(curl -s -m 5 "http://${ip}/api/info" | jq -r '.version // empty' || true)"
  [ "$running" = "$version" ] && break
  sleep 15
done
if [ "$running" != "$version" ]; then
  echo "Version ${version} was not live after 15 minutes (found '${running}')." >&2
  exit 1
fi

set +e
curl -s -m 10 -w '\nHTTP %{http_code}\n' "http://${ip}/health" | tee "$health"
curl -sf -m 10 -o /dev/null "http://${ip}/health"
health_status=$?
set -e
az storage blob upload \
  --account-name "$storage_account" \
  --container-name evidence \
  --name "health-${version}.txt" \
  --file "$health" \
  --auth-mode login \
  --overwrite \
  --only-show-errors >/dev/null
echo "App is live at http://${ip}"
exit "$health_status"
