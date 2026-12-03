{{- define "mzinga.deployment.replicas" }}
    {{- $replicas := 1 -}}
    {{- if eq .tier "pro" -}}
    {{- $replicas = 3 -}}
    {{- end -}}
    {{- if eq .tier "ultra" -}}
    {{- $replicas = .replicas | default 5 -}}
    {{- end -}}
    {{ $replicas }}
{{- end }}

{{- define "mzinga.hpas.maxReplicas" }}
    {{- $replicas := 1 -}}
    {{- if eq .Values.tenant.tier "pro" -}}
    {{- $replicas = 5 -}}
    {{- end -}}
    {{- if eq .Values.tenant.tier "ultra" -}}
    {{- $replicas = 7 -}}
    {{- end -}}
    {{ $replicas }}
{{- end }}

{{- define "mzinga.backup.schedule" }}
    {{- $scheduled_hour := (.Values.database.cron_jobs.scheduled_hour | default "0" | toString) -}}
    {{- $schedule := printf "0 %s 1 * *" $scheduled_hour -}}
    {{- if eq .Values.tenant.tier "pro" -}}
    {{- $schedule = printf "0 %s * * 0" $scheduled_hour -}}
    {{- end -}}
    {{- if eq .Values.tenant.tier "ultra" -}}
    {{- $schedule = printf "0 %s * * *" $scheduled_hour -}}
    {{- end -}}
    {{ $schedule }}
{{- end }}

{{- define "mzinga.spot_affinity" }}
  {{- if gt (len .Values.storageClasses.azure) 0 -}}
- key: "kubernetes.azure.com/scalesetpriority"
  operator: "In"
  values:
  - "spot"
  {{- else if gt (len .Values.storageClasses.aws) 0 -}}
- key: "eks.amazonaws.com/capacityType"
  operator: "In"
  values:
  - "SPOT"
  {{- else if gt (len .Values.storageClasses.google) 0 -}}
- key: "cloud.google.com/gke-provisioning"
  operator: "In"
  values:
  - "spot"
  {{- end -}}
{{- end }}

{{- define "mzinga.affinity" }}
  {{- if .affinity }}
affinity: {{- include "common.tplvalues.render" (dict "value" .affinity "context" .context) | nindent 8 }}
    {{- if eq .context.Values.nodePool.priority "Spot" }}
      {{- include "mzinga.spot_affinity" .context | nindent 14 }}
    {{- end }}
  {{- end }}
{{- end }}

{{- define "mzinga.tolerations" }}
  {{- if eq .context.Values.nodePool.priority "Spot" }}
  {{- $tolerations := concat .tolerations .context.Values.nodePool.spot.tolerations -}}
tolerations: {{- include "common.tplvalues.render" (dict "value" $tolerations "context" .context) | nindent 8 }}
  {{- else -}}
tolerations: {{- include "common.tplvalues.render" (dict "value" .tolerations "context" .context) | nindent 8 }}
  {{- end }}
{{- end }}


{{- define "mzinga.image" }}
image: {{ .image.registry }}/{{ .image.repository }}:{{ default "latest" .image.tag }}
{{- end }}

{{- define "mzinga.dd_unified_tagging.labels" }}
tags.datadoghq.com/env: "{{ .context.Values.env }}"
tags.datadoghq.com/service: "{{ .item.name }}"
tags.datadoghq.com/version: "{{ .item.image.tag }}"
{{- end }}

{{- define "mzinga.dd_unified_tagging.env_variables" }}
- name: DD_ENV
  valueFrom:
    fieldRef:
      fieldPath: metadata.labels['tags.datadoghq.com/env']
- name: DD_SERVICE
  valueFrom:
    fieldRef:
      fieldPath: metadata.labels['tags.datadoghq.com/service']
- name: DD_VERSION
  valueFrom:
    fieldRef:
      fieldPath: metadata.labels['tags.datadoghq.com/version']
- name: DD_LOGS_INJECTION
  value: 'true'
{{- end }}

{{/*
File storage (see .Values.storage). Shared by the api and backoffice deployments.
*/}}
{{- define "mzinga.storage.validate" -}}
{{- $providers := list "local" "s3" "azure" "gcs" -}}
{{- if not (has .Values.storage.provider $providers) -}}
{{- fail (printf "storage.provider must be one of %s, got %q" (join ", " $providers) .Values.storage.provider) -}}
{{- end -}}
{{- range $key, $_ := .Values.storage.config -}}
{{- if regexMatch "SECRET|ACCESS_KEY_ID|ACCOUNT_KEY|CONNECTION_STRING|CREDENTIALS|PASSWORD|TOKEN" $key -}}
{{- fail (printf "storage.config.%s looks like a credential: put it in the Secret named by storage.secretRef" $key) -}}
{{- end -}}
{{- if or (hasPrefix "PAYLOAD_PUBLIC_" $key) (eq $key "STORAGE_PROVIDER") -}}
{{- fail (printf "storage.config.%s is not allowed: use storage.provider, and never PAYLOAD_PUBLIC_ keys" $key) -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "mzinga.storage.serviceAccountName" -}}
{{- if .Values.storage.serviceAccount.create -}}
{{- default (printf "%s-storage" .Release.Name) .Values.storage.serviceAccount.name -}}
{{- else -}}
{{- .Values.storage.serviceAccount.name -}}
{{- end -}}
{{- end }}

{{- define "mzinga.storage.env" -}}
- name: STORAGE_PROVIDER
  value: {{ .Values.storage.provider | quote }}
{{- range $key, $value := .Values.storage.config }}
- name: {{ $key }}
  value: {{ $value | toString | quote }}
{{- end }}
{{- end }}

{{- define "mzinga.storage.envFrom" -}}
{{- if .Values.storage.secretRef }}
- secretRef:
    name: {{ .Values.storage.secretRef }}
{{- end }}
{{- end }}
