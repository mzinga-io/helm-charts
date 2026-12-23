{{- define "mongodb.image" -}}
{{ .Values.image.registry }}/{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}
{{- end }}

{{- define "mongodb.rootSecret" -}}
{{- default (printf "%s-root" .Values.name) .Values.existingSecret -}}
{{- end }}

{{- define "mongodb.appSecret" -}}
{{- default (printf "%s-app" .Values.name) .Values.existingAppSecret -}}
{{- end }}

{{/* Members as host:port, comma separated: the names the replica set is configured with. */}}
{{- define "mongodb.hosts" -}}
{{- $hosts := list -}}
{{- range $i := until (int .Values.replicas) -}}
{{- $hosts = append $hosts (printf "%s-%d.%s-hl.%s.svc:27017" $.Values.name $i $.Values.name $.Release.Namespace) -}}
{{- end -}}
{{- join "," $hosts -}}
{{- end }}

{{- define "mongodb.labels" -}}
app: mzinga-mongodb
role: {{ .role }}
{{- end }}

{{- define "mongodb.podSecurity" -}}
automountServiceAccountToken: false
enableServiceLinks: false
securityContext: {runAsNonRoot: true, runAsUser: 999, runAsGroup: 999, fsGroup: 999, fsGroupChangePolicy: OnRootMismatch, seccompProfile: {type: RuntimeDefault}}
{{- with .Values.imagePullSecrets }}
imagePullSecrets: {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .Values.nodeSelector }}
nodeSelector: {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .Values.tolerations }}
tolerations: {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}

{{- define "mongodb.containerSecurity" -}}
securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: {drop: [ALL]}}
{{- end }}
