{{/*
Kestra and its PostgreSQL (see .Values.kestra).
*/}}
{{- define "mzinga.kestra.validate" -}}
{{- if .Values.kestra.enabled -}}
{{- if not (include "mzinga.app.serviceAccountName" .) -}}
  {{- fail "kestra.enabled needs restart.enabled or storage.serviceAccount: Mzinga updates the pipeline credentials and restarts Kestra with that ServiceAccount" -}}
{{- end -}}
{{- if not .Values.kestra.postgresql.enabled -}}
{{- $db := .Values.kestra.externalDatabase -}}
{{- if not (and $db.host $db.existingSecret) -}}
  {{- fail "kestra.postgresql.enabled is false: kestra.externalDatabase.host and kestra.externalDatabase.existingSecret are required" -}}
{{- end -}}
{{- if not (has $db.sslMode (list "disable" "require" "verify-ca" "verify-full")) -}}
  {{- fail (printf "kestra.externalDatabase.sslMode must be disable, require, verify-ca or verify-full, got %q" $db.sslMode) -}}
{{- end -}}
{{- if and (hasPrefix "verify" $db.sslMode) (not $db.caSecret.name) -}}
  {{- fail (printf "kestra.externalDatabase.sslMode %s needs kestra.externalDatabase.caSecret.name" $db.sslMode) -}}
{{- end -}}
{{- end -}}
{{- if le (int .Values.kestra.terminationGracePeriodSeconds) (int .Values.kestra.drainSeconds) -}}
  {{- fail "kestra.terminationGracePeriodSeconds must be greater than kestra.drainSeconds" -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "mzinga.kestra.internalSecret" -}}
{{- default (printf "%s-internal" .Values.kestra.name) .Values.kestra.existingSecret -}}
{{- end }}

{{/* Pipeline credentials: created empty, filled by Mzinga, read by Kestra. */}}
{{- define "mzinga.kestra.credentialsSecret" -}}
{{- printf "%s-credentials" .Values.kestra.name -}}
{{- end }}

{{- define "mzinga.kestra.labels" -}}
app: mzinga-kestra
role: {{ .role }}
{{- end }}

{{/* JDBC URL, without credentials. */}}
{{- define "mzinga.kestra.jdbcUrl" -}}
{{- if .Values.kestra.postgresql.enabled -}}
jdbc:postgresql://{{ .Values.kestra.postgresql.name }}:5432/kestra
{{- else -}}
{{- $db := .Values.kestra.externalDatabase -}}
jdbc:postgresql://{{ $db.host }}:{{ $db.port }}/{{ $db.database }}?sslmode={{ $db.sslMode }}{{ if $db.caSecret.name }}&sslrootcert=/etc/database-ca/ca.crt{{ end }}
{{- end -}}
{{- end }}

{{/* Settings for api, backoffice, relay (starts the pipelines) and scheduler; nothing when Kestra is off. */}}
{{- define "mzinga.kestra.env" -}}
{{- if .Values.kestra.enabled }}
- name: KESTRA_ENABLED
  value: "true"
- name: MZINGA_KESTRA_URL
  value: http://{{ .Values.kestra.name }}:8080
- name: MZINGA_KESTRA_DEPLOYMENT
  value: {{ .Values.kestra.name }}
- name: MZINGA_KESTRA_CREDENTIALS_SECRET
  value: {{ include "mzinga.kestra.credentialsSecret" . }}
# Where Kestra calls Mzinga.
- name: MZINGA_KESTRA_CALLBACK_URL
  value: http://{{ .Values.api.name }}-svc:{{ .Values.containerPort | default 3000 }}
- name: MZINGA_KESTRA_WORKER_THREADS
  value: {{ .Values.kestra.workerThreads | quote }}
- name: MZINGA_KESTRA_RETENTION_DAYS
  value: {{ .Values.kestra.retentionDays | quote }}
{{- range $env, $key := dict "MZINGA_KESTRA_USERNAME" "username" "MZINGA_KESTRA_PASSWORD" "password" "MZINGA_KESTRA_API_KEY" "mzinga-api-key" }}
- name: {{ $env }}
  valueFrom:
    secretKeyRef:
      name: {{ include "mzinga.kestra.internalSecret" $ }}
      key: {{ $key }}
{{- end }}
{{- end }}
{{- end }}

{{- define "mzinga.kestra.databaseCa" -}}
{{- if not .Values.kestra.postgresql.enabled -}}{{ .Values.kestra.externalDatabase.caSecret.name }}{{- end -}}
{{- end }}
