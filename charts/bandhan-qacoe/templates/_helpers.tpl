{{- define "bandhan-qacoe.image" -}}
{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}
{{- end }}

{{- define "bandhan-qacoe.podLabels" -}}
{{- if .Values.workloadIdentity.clientId -}}
azure.workload.identity/use: "true"
{{- end }}
{{- end }}

{{- define "bandhan-qacoe.secretVolume" -}}
{{- if .Values.keyVault.name -}}
- name: secrets-store
  csi:
    driver: secrets-store.csi.k8s.io
    readOnly: true
    volumeAttributes:
      secretProviderClass: postgres
{{- end }}
{{- end }}

{{- define "bandhan-qacoe.secretVolumeMount" -}}
{{- if .Values.keyVault.name -}}
- name: secrets-store
  mountPath: /mnt/secrets-store
  readOnly: true
{{- end }}
{{- end }}

{{- define "bandhan-qacoe.telemetryEnv" -}}
- name: APP_ENVIRONMENT
  value: {{ .Values.environment | quote }}
- name: APP_RESOURCE_GROUP
  value: {{ .Values.resourceGroup | quote }}
- name: APP_VERSION
  value: {{ .Values.image.tag | default .Chart.AppVersion | quote }}
{{- if .Values.serviceBus.namespace }}
- name: SERVICEBUS_NAMESPACE
  value: {{ .Values.serviceBus.namespace | quote }}
- name: SERVICEBUS_QUEUE
  value: {{ .Values.serviceBus.queue | quote }}
{{- end }}
{{- if .Values.appInsights.connectionString }}
- name: APPLICATIONINSIGHTS_CONNECTION_STRING
  value: {{ .Values.appInsights.connectionString | quote }}
{{- end }}
{{- end }}
