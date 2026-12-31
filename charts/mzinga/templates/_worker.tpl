{{/*
Deployment for one background loop of Mzinga (scheduled tasks, outbox relay):
the api image without a Service, reading from the primary.
Input: dict "role" <scheduler or relay, also the values key> "context" $
*/}}
{{- define "mzinga.worker.deployment" -}}
{{- $ctx := .context }}
{{- $values := index $ctx.Values .role }}
{{- $image := dict "repository" ($values.image.repository | default $ctx.Values.api.image.repository) "tag" ($values.image.tag | default $ctx.Values.api.image.tag) "registry" ($values.image.registry | default $ctx.Values.api.image.registry) }}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ $values.name }}
  labels:
    app: mzinga
    role: {{ .role }}
    helm.sh/chart: "{{ $ctx.Chart.Name }}-{{ $ctx.Chart.Version }}"
spec:
  replicas: {{ $values.replicas | default 1 }}
  revisionHistoryLimit: 3
  selector:
    matchLabels:
      app: mzinga
      role: {{ .role }}
  template:
    metadata:
      labels:
        app: mzinga
        role: {{ .role }}
        helm.sh/chart: "{{ $ctx.Chart.Name }}-{{ $ctx.Chart.Version }}"
        {{- range $key, $value := $ctx.Values.storage.podLabels }}
        {{ $key }}: {{ $value | toString | quote }}
        {{- end }}
      {{- include "mzinga.podAnnotations" (dict "configMaps" (list "api-configMap.yaml" "common-configMap.yaml") "checksums" (dict "credentials" (toJson (list $ctx.Values.secret $ctx.Values.sendgridApiKey $ctx.Values.credentials))) "context" $ctx) | nindent 6 }}
    spec:
      {{- with (include "mzinga.app.serviceAccountName" $ctx) }}
      serviceAccountName: {{ . }}
      {{- end }}
      {{- include "mzinga.affinity" (dict "affinity" $values.affinity "context" $ctx) | nindent 6 }}
      {{- include "mzinga.tolerations" (dict "tolerations" $values.tolerations "context" $ctx) | nindent 6 }}
      {{- with (include "mzinga.containerUser.pod" $ctx) }}{{ . | nindent 6 }}{{- end }}
      {{- with (include "mzinga.containerUser.initContainers" (dict "image" $image "context" $ctx)) }}{{ . | nindent 6 }}{{- end }}
      containers:
        - name: {{ .role }}
          {{- include "mzinga.image" (dict "image" $image "defaultTag" $ctx.Chart.AppVersion "context" $ctx) | nindent 10 }}
          {{- with (include "mzinga.containerUser.container" $ctx) }}{{ . | nindent 10 }}{{- end }}
          ports:
            - containerPort: {{ $ctx.Values.containerPort | default 3000 }}
            {{- include "mzinga.metrics.containerPort" $ctx | nindent 12 }}
          envFrom:
            {{- with (include "mzinga.database.envFrom" (dict "context" $ctx)) }}{{ . | nindent 12 }}{{- end }}
            - configMapRef:
                name: {{ $ctx.Values.common.name }}
            - secretRef:
                name: {{ include "mzinga.credentials.secretName" $ctx }}
            - configMapRef:
                name: {{ $ctx.Values.api.name }}-customization
            {{- with (include "mzinga.storage.envFrom" $ctx) }}{{ . | nindent 12 }}{{- end }}
            {{- with (include "mzinga.events.envFrom" $ctx) }}{{ . | nindent 12 }}{{- end }}
          env:
            # No Service: nothing is served, the loop only needs Mzinga running.
            - name: MZINGA_MODE
              value: api
            # The loop writes: read from the primary.
            {{- include "mzinga.database.env" (dict "options" $ctx.Values.database.additionalOptions.backoffice "context" $ctx) | nindent 12 }}
            {{- with (include "mzinga.rabbitmq.env" $ctx) }}{{ . | nindent 12 }}{{- end }}
            - name: MZINGA_PUBLIC_SERVER_URL
              value: {{ $ctx.Values.api.publicURL }}
            - name: OTEL_CONSOLE_EXPORTER
              value: {{ $ctx.Values.api.otel_console_exporter | quote }}
            - name: OTEL_LOG_LEVEL
              value: {{ $ctx.Values.api.otel_log_level }}
            - name: SERVICE_NAME
              value: {{ $values.name }}
            {{- include "mzinga.storage.env" $ctx | nindent 12 }}
            {{- with (include "mzinga.events.env" $ctx) }}{{ . | nindent 12 }}{{- end }}
            {{- with (include "mzinga.kestra.env" $ctx) }}{{ . | nindent 12 }}{{- end }}
            {{- with (include "mzinga.relay.env" (dict "workload" .role "context" $ctx)) }}{{ . | nindent 12 }}{{- end }}
            {{- include "mzinga.metrics.env" $ctx | nindent 12 }}
            {{- include "mzinga.scheduler.env" (dict "workload" .role "context" $ctx) | nindent 12 }}
          {{- with $values.resources }}
          resources: {{- toYaml . | nindent 12 }}
          {{- end }}
          imagePullPolicy: Always
          livenessProbe:
            httpGet:
              path: /probes/api/health
              port: {{ $ctx.Values.containerPort | default 3000 }}
            initialDelaySeconds: 10
            timeoutSeconds: 10
            periodSeconds: 30
          readinessProbe:
            httpGet:
              path: /probes/ready
              port: {{ $ctx.Values.containerPort | default 3000 }}
            initialDelaySeconds: 10
            timeoutSeconds: 10
            periodSeconds: 30
          startupProbe:
            httpGet:
              path: /probes/startup
              port: {{ $ctx.Values.containerPort | default 3000 }}
            initialDelaySeconds: 10
            timeoutSeconds: 10
            periodSeconds: 30
          volumeMounts:
          - mountPath: "/app/{{ $ctx.Values.tenant.name }}"
            name: tenant-mount
      volumes:
      - name: tenant-mount
        {{- include "mzinga.persistence.tenantVolume" $ctx | nindent 8 }}
{{- end }}
