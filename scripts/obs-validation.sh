#!/usr/bin/env bash
# Runs observability tests OBS-001 to OBS-012 against one environment and writes the evidence to OUT_DIR.
set -euo pipefail

environment="${1:?usage: obs-validation.sh dev|qa|prod}"
label="${environment^^}"
name="BandhanQACoE-${label}"
resource_group="$name"
node_group="${name}-nodes"
storage_account="bandhanqacoe${environment}st"
namespace="bandhan-qacoe"
out="${OUT_DIR:-$PWD/obs-evidence}"
mkdir -p "$out"
results="$out/results.md"
failures=0

az config set extension.use_dynamic_install=yes_without_prompt --only-show-errors >/dev/null

workspace_id="$(az monitor log-analytics workspace show -g "$resource_group" -n "$name" --query customerId -o tsv)"
cluster_id="$(az aks show -g "$resource_group" -n "$name" --query id -o tsv)"
ip="$(az network public-ip list --resource-group "$node_group" \
  --query "[?tags.\"k8s-azure-service\"=='traefik/traefik'].ipAddress | [0]" -o tsv)"
[ -n "$ip" ] || { echo "No public IP found for the Traefik service in ${node_group}." >&2; exit 1; }
base="http://${ip}"

correlation_id() {
  curl -s -m 30 -D - -o /dev/null "$@" | tr -d '\r' | awk -F': ' 'tolower($1) == "x-correlation-id" { print $2 }'
}

echo "Generating traffic against ${base}"
info_id="$(correlation_id "${base}/api/info")"
log_id="$(correlation_id "${base}/api/test/log")"
error_id="$(correlation_id "${base}/api/test/error")"
slow_id="$(correlation_id "${base}/api/test/slow?ms=3000")"
ok_event="$(curl -s -m 30 -X POST "${base}/api/events" -H 'content-type: application/json' \
  -d '{"customerId":"obs-010","simulateFailure":false}')"
fail_event="$(curl -s -m 30 -X POST "${base}/api/events" -H 'content-type: application/json' \
  -d '{"customerId":"obs-011","simulateFailure":true}')"
event_id="$(jq -r '.traceId' <<<"$ok_event")"
failed_message="$(jq -r '.messageId' <<<"$fail_event")"
# Push the API failure rate above the 5% alert threshold for OBS-005.
for _ in $(seq 1 20); do curl -s -m 10 -o /dev/null "${base}/api/test/error"; done

jq -n --arg info "$info_id" --arg log "$log_id" --arg error "$error_id" --arg slow "$slow_id" \
  --arg event "$event_id" --arg failed "$failed_message" --arg ip "$ip" \
  '{ingressIp: $ip, info: $info, log: $log, error: $error, slow: $slow, event: $event, failedMessageId: $failed}' \
  > "$out/correlation-ids.json"

# Logs and telemetry take a few minutes to arrive; every check retries until this deadline.
deadline=$(( $(date +%s) + ${INGESTION_WAIT_SECONDS:-900} ))

wait_for() {
  local command="$1" condition="$2" result
  while :; do
    result="$(eval "$command" 2>/dev/null || echo '[]')"
    if jq -e "$condition" <<<"$result" >/dev/null 2>&1 || [ "$(date +%s)" -ge "$deadline" ]; then
      printf '%s' "$result"
      return
    fi
    sleep 30
  done
}

kql() {
  printf 'az monitor log-analytics query -w %q --timespan PT2H -o json --analytics-query %q' "$workspace_id" "$1"
}

printf '# Observability validation: %s\n\nIngress: %s\n\n| Test | Req. | Scenario | Result | Evidence |\n|---|---|---|---|---|\n' \
  "$label" "$base" > "$results"

check() {
  local id="$1" requirement="$2" scenario="$3" command="$4" condition="$5" note="${6:-}" evidence status
  echo "Running ${id}: ${scenario}"
  evidence="$(wait_for "$command" "$condition")"
  printf '%s\n' "$evidence" > "$out/${id}.json"
  if jq -e "$condition" <<<"$evidence" >/dev/null 2>&1; then
    status="PASS"
  else
    status="FAIL"
    failures=$((failures + 1))
  fi
  printf '| %s | %s | %s | %s | %s.json %s |\n' "$id" "$requirement" "$scenario" "$status" "$id" "$note" >> "$results"
}

check OBS-001 ST-068 "Generate an application log" \
  "$(kql "ContainerLogV2 | where PodNamespace == '${namespace}' and tostring(LogMessage) has '${log_id}' | project TimeGenerated, PodName, LogMessage")" \
  'length > 0'

check OBS-002 ST-068 "Generate an application error" \
  "$(kql "ContainerLogV2 | where PodNamespace == '${namespace}' and tostring(LogMessage) has '${error_id}' | where tostring(LogMessage.LogLevel) == 'Error' | project TimeGenerated, PodName, Level = tostring(LogMessage.LogLevel), Message = tostring(LogMessage.Message)")" \
  'length > 0'

check OBS-003 ST-068 "Search by correlation ID" \
  "$(kql "union (ContainerLogV2 | where tostring(LogMessage) has '${event_id}' | summarize Rows = count() by Source = 'ContainerLogV2'), (AppRequests | where OperationId == '${event_id}' | summarize Rows = count() by Source = strcat('AppRequests/', AppRoleName)), (AppDependencies | where OperationId == '${event_id}' | summarize Rows = count() by Source = strcat('AppDependencies/', AppRoleName))")" \
  '[.[].Source] | (index("ContainerLogV2") != null) and (index("AppRequests/bandhan-qacoe-api") != null) and (index("AppRequests/bandhan-qacoe-consumer") != null)'

check OBS-004 ST-069 "Review AKS CPU and memory" \
  "az monitor metrics list --resource '${cluster_id}' --metric node_cpu_usage_percentage node_memory_working_set_percentage --offset 30m --interval PT5M -o json" \
  '[.value[] | select([.timeseries[].data[] | select(.average != null)] | length > 0)] | length == 2'

check OBS-005 ST-069 "Trigger the alert condition" \
  "az rest --method get --url 'https://management.azure.com${cluster_id%%/resourceGroups/*}/providers/Microsoft.AlertsManagement/alerts?api-version=2019-05-05-preview&targetResourceGroup=${resource_group}&timeRange=1h' -o json" \
  "[.value[] | select(.properties.essentials.alertRule | ascii_downcase | endswith(\"/${name,,}-api-failure-rate\"))] | length > 0" \
  "(alert fired; attach the email and Teams message)"

check OBS-006 ST-069 "Check pod health" \
  "$(kql "KubePodInventory | where Namespace == '${namespace}' | summarize arg_max(TimeGenerated, PodStatus, ContainerRestartCount) by Name")" \
  'length > 0'

check OBS-007 ST-070 "Call the sample API" \
  "$(kql "AppRequests | where OperationId == '${info_id}' | project TimeGenerated, AppRoleName, Name, DurationMs, ResultCode, Success")" \
  'length > 0'

check OBS-008 ST-070 "Raise a controlled exception" \
  "$(kql "AppExceptions | where OperationId == '${error_id}' | project TimeGenerated, AppRoleName, ExceptionType, OuterMessage")" \
  'length > 0'

check OBS-009 ST-070 "Send a slow request" \
  "$(kql "AppRequests | where OperationId == '${slow_id}' | project TimeGenerated, Name, DurationMs, ResultCode")" \
  'length > 0 and (.[0].DurationMs | tonumber) >= 3000'

check OBS-010 ST-071 "Publish a valid event" \
  "$(kql "AppRequests | where OperationId == '${event_id}' and AppRoleName == 'bandhan-qacoe-consumer' | project TimeGenerated, Name, Success, DurationMs")" \
  'length > 0 and all(.[]; .Success == "True" or .Success == true)'

check OBS-011 ST-071 "Simulate a consumer failure" \
  "$(kql "ContainerLogV2 | where PodNamespace == '${namespace}' and tostring(LogMessage) has '${failed_message}' and tostring(LogMessage.Message) startswith 'Processing customer event' | project TimeGenerated, DeliveryCount = toint(LogMessage.State.DeliveryCount) | order by DeliveryCount asc")" \
  '[.[].DeliveryCount | tonumber] | max >= 2'

check OBS-012 ST-071 "Exhaust delivery attempts" \
  "az servicebus queue show -g '${resource_group}' --namespace-name '${name}' -n customer-events --query '{deadLetterMessageCount: countDetails.deadLetterMessageCount}' -o json" \
  '.deadLetterMessageCount > 0' \
  "(reason MaxDeliveryCountExceeded is shown in Service Bus Explorer)"

printf '\n%s test(s) failed.\n' "$failures" >> "$results"
cat "$results"

az storage blob upload-batch \
  --account-name "$storage_account" \
  --destination evidence \
  --destination-path "observability/${environment}/${BUILD_ID:-$(date -u +%Y%m%dT%H%M%SZ)}" \
  --source "$out" \
  --auth-mode login \
  --overwrite \
  --only-show-errors >/dev/null

exit $(( failures > 0 ))
