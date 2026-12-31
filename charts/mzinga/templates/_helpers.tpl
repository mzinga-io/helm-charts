{{/*
Workloads that the scaling, disruption budget and spread helpers apply to.
key: values key, app/role: the Deployment selector labels, tiered: replicas follow tenant.tier,
autoscale: an HPA can be created.
*/}}
{{- define "mzinga.workloads" -}}
- {key: api, app: mzinga, role: api, tiered: true, autoscale: true}
- {key: backoffice, app: mzinga, role: backoffice, tiered: true, autoscale: true}
- {key: ws, app: mzinga-frontend, role: ws, tiered: true, autoscale: true}
- {key: sampleFrontend, app: mzinga-frontend, role: sample-frontend, tiered: true, autoscale: false}
- {key: sync, app: mzinga, role: sync, tiered: false, autoscale: false}
{{- end }}

{{/*
Returns the workload entry from mzinga.workloads for .key, as YAML.
*/}}
{{- define "mzinga.workload" -}}
{{- $key := .key -}}
{{- range (include "mzinga.workloads" . | fromYamlArray) }}
{{- if eq .key $key }}{{ toYaml . }}{{ end }}
{{- end }}
{{- end }}

{{/*
Whether a workload is rendered at all ("true" or "").
Input: dict "key" <values key> "context" $
*/}}
{{- define "mzinga.workload.enabled" -}}
{{- $values := index .context.Values .key -}}
{{- if or (has .key (list "api" "backoffice")) $values.enabled }}true{{ end }}
{{- end }}

{{/*
Replica and autoscaling settings for a workload, as YAML:
replicas, autoscaling, minReplicas, maxReplicas, targetCPU, targetMemory, behavior.

Tier defaults (unchanged from the former tiers/*.yaml HPAs):
- basic: <key>.replicas, no HPA
- pro: 3 replicas, HPA 3-5
- ultra: <key>.replicas (5 when empty), HPA up to 7
- custom: customTier.minReplicas, HPA up to customTier.maxReplicas when it is higher
<key>.autoscaling.enabled/minReplicas/maxReplicas override them.
Input: dict "key" <values key> "context" $
*/}}
{{- define "mzinga.scaling" -}}
{{- $ctx := .context -}}
{{- $w := include "mzinga.workload" (dict "key" .key) | fromYaml -}}
{{- $values := index $ctx.Values .key -}}
{{- $tier := $ctx.Values.tenant.tier | default "basic" -}}
{{- $replicas := int ($values.replicas | default 1) -}}
{{- $max := $replicas -}}
{{- $enabled := false -}}
{{- if $w.tiered -}}
  {{- if eq $tier "pro" -}}
    {{- $replicas = 3 -}}
    {{- $max = 5 -}}
    {{- $enabled = $w.autoscale -}}
  {{- else if eq $tier "ultra" -}}
    {{- $replicas = int ($values.replicas | default 5) -}}
    {{- $max = max 7 $replicas -}}
    {{- $enabled = $w.autoscale -}}
  {{- else if eq $tier "custom" -}}
    {{- $custom := $ctx.Values.customTier | default dict -}}
    {{- $replicas = int ($custom.minReplicas | default 0) -}}
    {{- $max = int ($custom.maxReplicas | default 0) -}}
    {{- $enabled = and $w.autoscale (gt $max $replicas) -}}
  {{- end -}}
{{- end -}}
{{- $as := $values.autoscaling | default dict -}}
{{- $global := $ctx.Values.autoscaling | default dict -}}
{{- if and $w.autoscale (not (kindIs "invalid" $as.enabled)) -}}
  {{- $enabled = $as.enabled -}}
{{- end -}}
{{- $min := $replicas -}}
{{- with $as.minReplicas }}{{ $min = int . }}{{ end -}}
{{- with $as.maxReplicas }}{{ $max = int . }}{{ end -}}
{{- $cpu := ternary $as.targetCPUUtilizationPercentage $global.targetCPUUtilizationPercentage (hasKey $as "targetCPUUtilizationPercentage") -}}
{{- $memory := ternary $as.targetMemoryUtilizationPercentage $global.targetMemoryUtilizationPercentage (hasKey $as "targetMemoryUtilizationPercentage") -}}
{{- $behavior := ternary $as.behavior $global.behavior (hasKey $as "behavior") -}}
{{- if $enabled -}}
  {{- if lt $min 1 -}}
    {{- fail (printf "%s.autoscaling.minReplicas must be at least 1" .key) -}}
  {{- end -}}
  {{- if gt $min $max -}}
    {{- fail (printf "%s.autoscaling: minReplicas (%d) is greater than maxReplicas (%d)" .key $min $max) -}}
  {{- end -}}
  {{- if not (or $cpu $memory) -}}
    {{- fail (printf "%s.autoscaling: set targetCPUUtilizationPercentage or targetMemoryUtilizationPercentage" .key) -}}
  {{- end -}}
{{- end }}
replicas: {{ $replicas }}
autoscaling: {{ $enabled }}
minReplicas: {{ ternary $min $replicas $enabled }}
maxReplicas: {{ $max }}
targetCPU: {{ $cpu | default 0 }}
targetMemory: {{ $memory | default 0 }}
behavior: {{- toYaml ($behavior | default dict) | nindent 2 }}
{{- end }}

{{/*
spec.replicas for a Deployment. Left out when an HPA manages the replica count,
so that upgrades don't reset what the HPA scaled to.
Input: dict "key" <values key> "context" $
*/}}
{{- define "mzinga.replicas" -}}
{{- $s := include "mzinga.scaling" . | fromYaml -}}
{{- if not $s.autoscaling }}
replicas: {{ $s.replicas }}
{{- end }}
{{- end }}

{{/*
Pod topology spread constraints: <key>.topologySpreadConstraints when set, otherwise
the defaults from .Values.topologySpread (spread across nodes and zones).
Input: dict "key" <values key> "context" $
*/}}
{{- define "mzinga.topologySpread" -}}
{{- $ctx := .context -}}
{{- $w := include "mzinga.workload" (dict "key" .key) | fromYaml -}}
{{- $values := index $ctx.Values .key -}}
{{- $spread := $ctx.Values.topologySpread | default dict -}}
{{- if $values.topologySpreadConstraints }}
topologySpreadConstraints: {{- toYaml $values.topologySpreadConstraints | nindent 2 }}
{{- else if $spread.enabled }}
topologySpreadConstraints:
  {{- range $spread.topologyKeys }}
  - maxSkew: {{ $spread.maxSkew | default 1 }}
    topologyKey: {{ . }}
    whenUnsatisfiable: {{ $spread.whenUnsatisfiable | default "ScheduleAnyway" }}
    labelSelector:
      matchLabels:
        app: {{ $w.app }}
        role: {{ $w.role }}
    {{- if semverCompare ">=1.27-0" $ctx.Capabilities.KubeVersion.Version }}
    matchLabelKeys:
      - pod-template-hash
    nodeTaintsPolicy: Honor
    {{- end }}
  {{- end }}
{{- end }}
{{- end }}

{{/*
Pod template annotations: checksums of the ConfigMaps the pod loads, so a
configuration change rolls the pods, plus a per-release timestamp when
rolloutOnEveryUpgrade is enabled.
Input: dict "configMaps" (list "<template file>" ...) "context" $, optionally
"checksums" (dict "<name>" "<content>" ...) for content not in a listed template.
*/}}
{{- define "mzinga.podAnnotations" -}}
{{- $ctx := .context -}}
{{- $annotations := dict -}}
{{- range .configMaps }}
  {{- $_ := set $annotations (printf "checksum/%s" (trimSuffix ".yaml" .)) (include (print $ctx.Template.BasePath "/" .) $ctx | sha256sum) -}}
{{- end }}
{{- range $name, $content := (.checksums | default dict) }}
  {{- $_ := set $annotations (printf "checksum/%s" $name) ($content | sha256sum) -}}
{{- end }}
{{- if $ctx.Values.rolloutOnEveryUpgrade }}
  {{- $_ := set $annotations "releaseTime" (dateInZone "2006-01-02T15:04:05Z" (now) "UTC") -}}
{{- end }}
{{- with $annotations }}
annotations: {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}

{{/*
Checks tenant.tier and the custom tier settings.
*/}}
{{- define "mzinga.tier.validate" -}}
{{- $tier := .Values.tenant.tier | default "basic" -}}
{{- if not (has $tier (list "basic" "pro" "ultra" "custom")) -}}
  {{- fail (printf "tenant.tier must be basic, pro, ultra or custom, got %q" $tier) -}}
{{- end -}}
{{- if eq $tier "custom" -}}
  {{- $custom := .Values.customTier | default dict -}}
  {{- $min := int ($custom.minReplicas | default 0) -}}
  {{- $max := int ($custom.maxReplicas | default 0) -}}
  {{- if lt $min 1 -}}
    {{- fail "customTier.minReplicas (at least 1) is required when tenant.tier is custom" -}}
  {{- end -}}
  {{- if lt $max $min -}}
    {{- fail (printf "customTier.maxReplicas (%d) must be at least customTier.minReplicas (%d)" $max $min) -}}
  {{- end -}}
  {{- if and (eq (include "mzinga.persistence.manageVolumes" .) "true") (not (hasKey (.Values.persistence.volumes | default dict) "custom")) -}}
    {{- fail "persistence.volumes.custom is required when tenant.tier is custom: it defines the tenant volume <tenant>-pvc-custom" -}}
  {{- end -}}
  {{- if not (has ($custom.backupFrequency | default "daily") (list "daily" "weekly" "monthly")) -}}
    {{- fail (printf "customTier.backupFrequency must be daily, weekly or monthly, got %q" $custom.backupFrequency) -}}
  {{- end -}}
{{- end -}}
{{- end }}

{{/*
Public hostname of a workload: <key>.hostname (templated) when set, otherwise
api-<tenant>.<basedns>, admin-<tenant>.<basedns>, ws-<tenant>.<basedns>,
sample-fe-<tenant>.<basedns> or sync.<basedns>.
Input: dict "key" <values key> "context" $
*/}}
{{- define "mzinga.hostname" -}}
{{- $ctx := .context -}}
{{- $values := index $ctx.Values .key -}}
{{- $host := "" -}}
{{- if $values.hostname -}}
  {{- $host = tpl $values.hostname $ctx -}}
  {{- if not (regexMatch "^(\\*\\.)?[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$" $host) -}}
    {{- fail (printf "%s.hostname %q is not a valid lowercase DNS name" .key $host) -}}
  {{- end -}}
{{- else if eq .key "sync" -}}
  {{- $host = printf "sync.%s" $ctx.Values.basedns -}}
{{- else -}}
  {{- $prefix := get (dict "api" "api" "backoffice" "admin" "ws" "ws" "sampleFrontend" "sample-fe") .key -}}
  {{- $host = printf "%s-%s.%s" $prefix $ctx.Values.tenant.name $ctx.Values.basedns -}}
{{- end -}}
{{- $host -}}
{{- end }}

{{/*
Checks exposure settings.
*/}}
{{- define "mzinga.exposure.validate" -}}
{{- $type := .Values.exposure.type -}}
{{- if not (has $type (list "ingress" "gateway" "none")) -}}
  {{- fail (printf "exposure.type must be ingress, gateway or none, got %q" $type) -}}
{{- end -}}
{{- if and (eq $type "gateway") (not .Values.exposure.gateway.parentRefs) -}}
  {{- fail "exposure.gateway.parentRefs is required when exposure.type is gateway" -}}
{{- end -}}
{{- end }}

{{/*
Gateway API HTTPRoute for a workload.
Input: dict "name" <route name> "host" <hostname> "service" <service name> "port" <port>
            "metrics" <expose /metrics on port 8888> "route" <per-workload httpRoute values> "context" $
*/}}
{{- define "mzinga.httpRoute" -}}
{{- $ctx := .context -}}
{{- $gateway := $ctx.Values.exposure.gateway -}}
{{- $route := .route | default dict }}
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: {{ .name }}
  labels:
    helm.sh/chart: "{{ $ctx.Chart.Name }}-{{ $ctx.Chart.Version }}"
    {{- with $gateway.labels }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- with (merge (dict) ($route.annotations | default dict) ($gateway.annotations | default dict)) }}
  annotations: {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  parentRefs: {{- toYaml $gateway.parentRefs | nindent 4 }}
  hostnames:
    - {{ .host | quote }}
  rules:
    {{- if .metrics }}
    - matches:
        - path:
            type: PathPrefix
            value: /metrics
      backendRefs:
        - name: {{ .service }}
          port: 8888
    {{- end }}
    - matches:
        - path:
            type: PathPrefix
            value: /
      backendRefs:
        - name: {{ .service }}
          port: {{ .port }}
      {{- with $route.timeouts }}
      timeouts: {{- toYaml . | nindent 8 }}
      {{- end }}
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
    {{- if eq .Values.tenant.tier "custom" -}}
    {{- $frequency := .Values.customTier.backupFrequency | default "daily" -}}
    {{- $schedule = get (dict "daily" (printf "0 %s * * *" $scheduled_hour) "weekly" (printf "0 %s * * 0" $scheduled_hour) "monthly" (printf "0 %s 1 * *" $scheduled_hour)) $frequency -}}
    {{- end -}}
    {{ $schedule }}
{{- end }}

{{/*
"true" when the chart creates the tenant volumes, claims and storage classes
(persistence.manageVolumes, default true).
*/}}
{{- define "mzinga.persistence.manageVolumes" -}}
{{- $persistence := .Values.persistence | default dict -}}
{{- if and (hasKey $persistence "manageVolumes") (eq (toString $persistence.manageVolumes) "false") -}}
false
{{- else -}}
true
{{- end -}}
{{- end }}

{{/*
"true" when the workloads mount the tenant claim (persistence.enabled, default true).
*/}}
{{- define "mzinga.persistence.enabled" -}}
{{- $persistence := .Values.persistence | default dict -}}
{{- if and (hasKey $persistence "enabled") (eq (toString $persistence.enabled) "false") -}}
false
{{- else -}}
true
{{- end -}}
{{- end }}

{{/*
Source of the `tenant-mount` volume: the tenant claim, or an empty folder of the pod.
*/}}
{{- define "mzinga.persistence.tenantVolume" -}}
{{- if eq (include "mzinga.persistence.enabled" .) "true" -}}
persistentVolumeClaim:
  claimName: {{ .Values.tenant.name }}-pvc-{{ .Values.tenant.tier }}
{{- else -}}
emptyDir: {}
{{- end -}}
{{- end }}

{{/*
Pod `securityContext` of the workloads with a Mzinga image (containerUser).
*/}}
{{- define "mzinga.containerUser.pod" -}}
{{- if .Values.containerUser.runAsRoot -}}
securityContext:
  runAsUser: 0
{{- else -}}
{{- with .Values.containerUser.pod -}}
securityContext: {{- toYaml . | nindent 2 }}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
Container `securityContext` of the workloads with a Mzinga image.
*/}}
{{- define "mzinga.containerUser.container" -}}
{{- if not .Values.containerUser.runAsRoot -}}
{{- with .Values.containerUser.container -}}
securityContext: {{- toYaml . | nindent 2 }}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
"true" when an init container gives the tenant volume to user 1000: when set, or
for the hostPath volume of the chart (templates/volumes/pv.yaml).
*/}}
{{- define "mzinga.containerUser.fixVolumeOwner" -}}
{{- $user := .Values.containerUser -}}
{{- $hostPath := and (eq (include "mzinga.persistence.manageVolumes" .) "true") (not (or .Values.storageClasses.azure .Values.storageClasses.aws .Values.storageClasses.google)) -}}
{{- $wanted := ternary $hostPath $user.fixVolumeOwner (kindIs "invalid" $user.fixVolumeOwner) -}}
{{- if and $wanted (not $user.runAsRoot) (eq (include "mzinga.persistence.enabled" .) "true") -}}
true
{{- else -}}
false
{{- end -}}
{{- end }}

{{/*
Init container for a tenant volume that belongs to root. It looks at every file:
root can have written some later. `kestra` has files of other users.
Input: dict "image" <image values> "context" $
*/}}
{{- define "mzinga.containerUser.initContainers" -}}
{{- $ctx := .context -}}
{{- if eq (include "mzinga.containerUser.fixVolumeOwner" $ctx) "true" -}}
initContainers:
  - name: volume-owner
    {{- include "mzinga.image" (dict "image" .image "defaultTag" $ctx.Chart.AppVersion "context" $ctx) | nindent 4 }}
    command:
      - /bin/sh
      - -ec
      - |
        find "$0" -mindepth 1 -path "$0/kestra" -prune -o -mindepth 1 ! -user 1000 -exec chown -h 1000:1000 {} +
        [ "$(stat -c %u "$0")" = 1000 ] || chown 1000:1000 "$0"
      - /app/{{ $ctx.Values.tenant.name }}
    securityContext:
      runAsNonRoot: false
      runAsUser: 0
      allowPrivilegeEscalation: false
      capabilities:
        drop: [ALL]
        add: [CHOWN, DAC_OVERRIDE]
    volumeMounts:
      - mountPath: "/app/{{ $ctx.Values.tenant.name }}"
        name: tenant-mount
{{- end -}}
{{- end }}

{{/*
Images older than 2.7.0 write to folders of root at start: refused here, instead
of pods that don't start.
*/}}
{{- define "mzinga.containerUser.validate" -}}
{{- if not .Values.containerUser.runAsRoot -}}
{{- $images := dict "api" .Values.api.image "backoffice" .Values.backoffice.image "ws" .Values.ws.image "relay" .Values.relay.image "scheduler" .Values.scheduler.image -}}
{{- range $name, $image := $images -}}
{{- $tag := $image.tag | default "" | toString -}}
{{- if and (regexMatch "^[0-9]+\\.[0-9]+\\.[0-9]+" $tag) (semverCompare "<2.7.0-0" $tag) -}}
{{- fail (printf "%s.image.tag is %s, and images older than 2.7.0 run as root: use 2.7.0 or later, or set containerUser.runAsRoot to true" $name $tag) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
Without the tenant volume, refuses every setting that still keeps files on it.
*/}}
{{- define "mzinga.persistence.validate" -}}
{{- if eq (include "mzinga.persistence.enabled" .) "false" -}}
{{- $why := list -}}
{{- if eq .Values.storage.provider "local" -}}
{{- $why = append $why "storage.provider is local: uploaded files are on the volume" -}}
{{- end -}}
{{- if index (.Values.storage.config | default dict) "STORAGE_COLLECTIONS" | default "" | toString | trim -}}
{{- $why = append $why "storage.config.STORAGE_COLLECTIONS is set: the other upload collections are on the volume" -}}
{{- end -}}
{{- if .Values.kestra.enabled -}}
{{- $why = append $why "kestra.enabled is true: its files and database backups are on the volume" -}}
{{- end -}}
{{- if .Values.pvc_sync_hook.enabled -}}
{{- $why = append $why "pvc_sync_hook.enabled is true: it copies files between the volumes" -}}
{{- end -}}
{{- if .Values.sampleFrontend.enabled -}}
{{- $why = append $why "sampleFrontend.enabled is true: it reads the volume" -}}
{{- end -}}
{{- if $why -}}
{{- fail (printf "persistence.enabled can't be false while the tenant volume is in use. %s" (join "; " $why)) -}}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
Cloud whose Spot node label is used: nodePool.spot.cloud, or the cloud
configured in storageClasses when it is empty.
*/}}
{{- define "mzinga.spot_cloud" -}}
{{- $cloud := dig "spot" "cloud" "" (.Values.nodePool | default dict) | toString | lower -}}
{{- if not $cloud -}}
  {{- if gt (len .Values.storageClasses.azure) 0 -}}
    {{- $cloud = "azure" -}}
  {{- else if gt (len .Values.storageClasses.aws) 0 -}}
    {{- $cloud = "aws" -}}
  {{- else if gt (len .Values.storageClasses.google) 0 -}}
    {{- $cloud = "google" -}}
  {{- end -}}
{{- else if not (has $cloud (list "azure" "aws" "google")) -}}
  {{- fail (printf "nodePool.spot.cloud must be azure, aws or google, got %q" $cloud) -}}
{{- end -}}
{{- $cloud -}}
{{- end }}

{{- define "mzinga.spot_affinity" }}
  {{- $cloud := include "mzinga.spot_cloud" . -}}
  {{- if eq $cloud "azure" -}}
- key: "kubernetes.azure.com/scalesetpriority"
  operator: "In"
  values:
  - "spot"
  {{- else if eq $cloud "aws" -}}
- key: "eks.amazonaws.com/capacityType"
  operator: "In"
  values:
  - "SPOT"
  {{- else if eq $cloud "google" -}}
- key: "cloud.google.com/gke-provisioning"
  operator: "In"
  values:
  - "spot"
  {{- end -}}
{{- end }}

{{/*
Renders a value that may contain templates, e.g. `{{ .Values.tenant.name }}`.
Strings are rendered as they are, other values as YAML. Same output as
Bitnami common's "common.tplvalues.render", which this chart used to depend on.
Usage: {{ include "mzinga.tplvalues.render" (dict "value" .Values.path "context" $) }}
*/}}
{{- define "mzinga.tplvalues.render" -}}
{{- $value := typeIs "string" .value | ternary .value (.value | toYaml) }}
{{- if contains "{{" (toJson .value) }}
  {{- tpl $value .context }}
{{- else }}
  {{- $value }}
{{- end }}
{{- end -}}

{{/*
Pod affinity: the workload's `affinity` (templates allowed). With
`nodePool.priority: Spot`, the Spot node label of the cloud selected by
`storageClasses` (mzinga.spot_affinity) is also required: it's added to every
required node selector term, or as a new term when there is none.
Usage: {{ include "mzinga.affinity" (dict "affinity" .Values.api.affinity "context" $) }}
*/}}
{{- define "mzinga.affinity" }}
  {{- $affinity := dict }}
  {{- with .affinity }}
    {{- $affinity = include "mzinga.tplvalues.render" (dict "value" . "context" $.context) | fromYaml }}
  {{- end }}
  {{- if eq .context.Values.nodePool.priority "Spot" }}
    {{- $spot := include "mzinga.spot_affinity" .context | fromYamlArray }}
    {{- if $spot }}
      {{- $nodeAffinity := get $affinity "nodeAffinity" | default dict }}
      {{- $required := get $nodeAffinity "requiredDuringSchedulingIgnoredDuringExecution" | default dict }}
      {{- $terms := get $required "nodeSelectorTerms" | default (list dict) }}
      {{- $merged := list }}
      {{- range $terms }}
        {{- $expressions := concat (get . "matchExpressions" | default list) $spot }}
        {{- $merged = append $merged (merge (dict "matchExpressions" $expressions) .) }}
      {{- end }}
      {{- $_ := set $required "nodeSelectorTerms" $merged }}
      {{- $_ := set $nodeAffinity "requiredDuringSchedulingIgnoredDuringExecution" $required }}
      {{- $_ := set $affinity "nodeAffinity" $nodeAffinity }}
    {{- end }}
  {{- end }}
  {{- if $affinity }}
affinity: {{- toYaml $affinity | nindent 8 }}
  {{- end }}
{{- end }}

{{- define "mzinga.tolerations" }}
  {{- if eq .context.Values.nodePool.priority "Spot" }}
  {{- $tolerations := concat .tolerations .context.Values.nodePool.spot.tolerations -}}
tolerations: {{- include "mzinga.tplvalues.render" (dict "value" $tolerations "context" .context) | nindent 8 }}
  {{- else -}}
tolerations: {{- include "mzinga.tplvalues.render" (dict "value" .tolerations "context" .context) | nindent 8 }}
  {{- end }}
{{- end }}


{{/*
Effective image tag: .image.tag when set, otherwise .defaultTag (the chart appVersion for
api and backoffice), otherwise `latest`.
Input: dict "image" <image values> "defaultTag" <optional default>
*/}}
{{- define "mzinga.imageTag" -}}
{{- .image.tag | default .defaultTag | default "latest" -}}
{{- end }}

{{/*
Container image. Input: dict "image" <image values> "defaultTag" <optional default> "context" $
*/}}
{{- define "mzinga.image" }}
image: {{ .image.registry }}/{{ .image.repository }}:{{ include "mzinga.imageTag" . }}
{{- end }}

{{- define "mzinga.dd_unified_tagging.labels" }}
tags.datadoghq.com/env: "{{ .context.Values.env }}"
tags.datadoghq.com/service: "{{ .item.name }}"
tags.datadoghq.com/version: "{{ include "mzinga.imageTag" (dict "image" .item.image "defaultTag" .defaultTag) }}"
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
{{- if or (hasPrefix "PAYLOAD_PUBLIC_" $key) (hasPrefix "MZINGA_PUBLIC_" $key) (eq $key "STORAGE_PROVIDER") -}}
{{- fail (printf "storage.config.%s is not allowed: use storage.provider, and never PAYLOAD_PUBLIC_ or MZINGA_PUBLIC_ keys" $key) -}}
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

{{/*
Event delivery settings (see .Values.events). Shared by the api and backoffice deployments.
*/}}
{{- define "mzinga.events.validate" -}}
{{- range $key, $_ := .Values.events.config -}}
{{- if regexMatch "SECRET|KEY|PASSWORD|TOKEN|CREDENTIALS" $key -}}
{{- fail (printf "events.config.%s looks like a credential: put it in the Secret named by events.secretRef" $key) -}}
{{- end -}}
{{- if not (regexMatch "^(HOOKS|OUTBOX)_" $key) -}}
{{- fail (printf "events.config.%s is not an event delivery setting: only HOOKS_* and OUTBOX_* keys are allowed" $key) -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "mzinga.events.env" -}}
{{- range $key, $value := .Values.events.config }}
- name: {{ $key }}
  value: {{ $value | toString | quote }}
{{- end }}
{{- end }}

{{- define "mzinga.events.envFrom" -}}
{{- if .Values.events.secretRef }}
- secretRef:
    name: {{ .Values.events.secretRef }}
{{- end }}
{{- end }}

{{/*
Credentials for api and backoffice (see .Values.credentials): the Secret they
load with envFrom, chart-managed unless credentials.existingSecret is set.
*/}}
{{- define "mzinga.credentials.secretName" -}}
{{- default (printf "%s-credentials" .Values.common.name) .Values.credentials.existingSecret -}}
{{- end }}

{{- define "mzinga.credentials.validate" -}}
{{- range $key, $_ := .Values.credentials.env -}}
{{- if or (hasPrefix "PAYLOAD_PUBLIC_" $key) (hasPrefix "MZINGA_PUBLIC_" $key) -}}
{{- fail (printf "credentials.env.%s: PAYLOAD_PUBLIC_ and MZINGA_PUBLIC_ variables are built into the admin bundle and are never secret; use api.customization and backoffice.customization" $key) -}}
{{- end -}}
{{- if has $key (list "MZINGA_SECRET" "PAYLOAD_SECRET" "SENDGRID_API_KEY") -}}
{{- fail (printf "credentials.env.%s: use the `secret` and `sendgridApiKey` values" $key) -}}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
Credentials for the sync service (see .Values.sync.existingSecret).
*/}}
{{- define "mzinga.sync.secretName" -}}
{{- default (printf "%s-credentials" .Values.sync.name) .Values.sync.existingSecret -}}
{{- end }}

{{/*
ServiceAccount of api and backoffice: the storage one when set (workload
identity), else the restart one when restart.enabled, else none (namespace
default).
*/}}
{{- define "mzinga.app.serviceAccountName" -}}
{{- $storage := include "mzinga.storage.serviceAccountName" . -}}
{{- if $storage -}}
{{- $storage -}}
{{- else if .Values.restart.enabled -}}
{{- default (printf "%s-mzinga" .Release.Name) .Values.restart.serviceAccount.name -}}
{{- end -}}
{{- end }}

{{/*
Deployments the rolling restart patches: api, backoffice, and ws and the
dedicated scheduler and relay when they are deployed.
*/}}
{{- define "mzinga.restart.deployments" -}}
{{- $names := list .Values.api.name .Values.backoffice.name -}}
{{- if .Values.ws.enabled -}}{{- $names = append $names .Values.ws.name -}}{{- end -}}
{{- if eq (.Values.scheduler.mode | default "app") "dedicated" -}}{{- $names = append $names .Values.scheduler.name -}}{{- end -}}
{{- if eq (.Values.relay.mode | default "app") "dedicated" -}}{{- $names = append $names .Values.relay.name -}}{{- end -}}
{{- join "," $names -}}
{{- end }}

{{/* Env for the rolling restart (decision AO2). */}}
{{- define "mzinga.restart.env" -}}
{{- if .Values.restart.enabled }}
- name: MZINGA_RESTART_DEPLOYMENTS
  value: {{ include "mzinga.restart.deployments" . | quote }}
- name: POD_NAMESPACE
  valueFrom:
    fieldRef:
      fieldPath: metadata.namespace
{{- end }}
{{- end }}

{{/*
Settings removed in chart 2.0. Custom entity definitions live in the database
from Mzinga apps 2.0, so the jobs that copied definition files to the tenant
volume and restarted the pods are gone. Fail instead of silently ignoring a
release that still turns them on.
*/}}
{{- define "mzinga.removed.validate" -}}
{{- $hook := .Values.copy_files_hook | default dict -}}
{{- if $hook.enabled -}}
  {{- fail "copy_files_hook was removed in chart 2.0: custom entity definitions are managed through the API, see \"Upgrading to chart 2.0\" in the chart README" -}}
{{- end -}}
{{- end }}

{{/*
Scheduled tasks loop (ST1). "workload" is "app" (api and backoffice) or
"scheduler" (the dedicated Deployment).
*/}}
{{- define "mzinga.scheduler.env" -}}
{{- $mode := .context.Values.scheduler.mode | default "app" -}}
{{- $on := or (and (eq .workload "app") (eq $mode "app")) (and (eq .workload "scheduler") (eq $mode "dedicated")) -}}
- name: SCHEDULER_ENABLED
  value: {{ ternary "true" "false" $on | quote }}
{{- with .context.Values.scheduler.intervalMs }}
- name: SCHEDULER_INTERVAL_MS
  value: {{ int64 . | toString | quote }}
{{- end }}
{{- end }}

{{- define "mzinga.scheduler.validate" -}}
{{- $mode := .Values.scheduler.mode | default "app" -}}
{{- if not (has $mode (list "app" "dedicated" "off")) -}}
  {{- fail (printf "scheduler.mode must be app, dedicated or off, got %q" $mode) -}}
{{- end -}}
{{- end }}

{{/*
Outbox relay. "workload" is "app" (api and backoffice), "scheduler" or "relay"
(the dedicated Deployments). With relay.mode app nothing is rendered, so
events.config.OUTBOX_RELAY_ENABLED keeps working.
*/}}
{{- define "mzinga.relay.env" -}}
{{- if eq (.context.Values.relay.mode | default "app") "dedicated" }}
- name: OUTBOX_RELAY_ENABLED
  value: {{ ternary "true" "false" (eq .workload "relay") | quote }}
{{- end }}
{{- end }}

{{- define "mzinga.relay.validate" -}}
{{- $mode := .Values.relay.mode | default "app" -}}
{{- if not (has $mode (list "app" "dedicated")) -}}
  {{- fail (printf "relay.mode must be app or dedicated, got %q" $mode) -}}
{{- end -}}
{{- if and (eq $mode "dedicated") (hasKey (.Values.events.config | default dict) "OUTBOX_RELAY_ENABLED") -}}
  {{- fail "relay.mode dedicated sets OUTBOX_RELAY_ENABLED on every Deployment: remove it from events.config" -}}
{{- end -}}
{{- end }}

{{/*
Port that serves only /metrics, never the public one. mzinga-apps before 2.1
ignores METRICS_PORT.
*/}}
{{- define "mzinga.metrics.env" -}}
- name: METRICS_PORT
  value: "8888"
{{- end }}

{{- define "mzinga.metrics.containerPort" -}}
- name: metrics
  containerPort: 8888
{{- end }}

{{/*
"1" when the backoffice turns off email and password login. Same precedence
as Mzinga: MZINGA_PUBLIC_DISABLE_LOCAL_STRATEGY, when set, wins over
PAYLOAD_PUBLIC_DISABLE_LOCAL_STRATEGY.
*/}}
{{- define "mzinga.localStrategy.disabled" -}}
{{- $c := include "mzinga.customization" (dict "workload" "backoffice" "context" .) | fromYaml -}}
{{- $v := index $c "MZINGA_PUBLIC_DISABLE_LOCAL_STRATEGY" | default "" | toString -}}
{{- if eq $v "" -}}{{- $v = index $c "PAYLOAD_PUBLIC_DISABLE_LOCAL_STRATEGY" | default "" | toString -}}{{- end -}}
{{- $v -}}
{{- end }}

{{/*
The environment in a workload's customization ConfigMap: the release's
`<workload>.customization`, plus the chart defaults below under their
MZINGA_ name, each one only when the release sets neither its MZINGA_ nor its
PAYLOAD_ name. So a release can use either name without the default overriding
it or conflicting with it. A key set to null is dropped and gets no default.
*/}}
{{- define "mzinga.customization.defaults" -}}
api:
  PUBLIC_DISABLED_ENTITIES_SLUGS: organizations,projects,environments,assets
backoffice:
  PUBLIC_DISABLED_ENTITIES_SLUGS: organizations,projects,environments,assets
  PUBLIC_DISABLE_LOCAL_STRATEGY: "0"
{{- end }}

{{- define "mzinga.customization" -}}
{{- $values := (index .context.Values .workload).customization | default dict -}}
{{- $defaults := index (include "mzinga.customization.defaults" . | fromYaml) .workload | default dict -}}
{{- $env := dict -}}
{{- range $key, $value := $values -}}
{{- if not (kindIs "invalid" $value) -}}
{{- $_ := set $env $key $value -}}
{{- end -}}
{{- end -}}
{{- range $name, $value := $defaults -}}
{{- if not (or (hasKey $values (printf "MZINGA_%s" $name)) (hasKey $values (printf "PAYLOAD_%s" $name))) -}}
{{- $_ := set $env (printf "MZINGA_%s" $name) $value -}}
{{- end -}}
{{- end -}}
{{- toYaml $env -}}
{{- end }}

{{/*
Database connection. One of: the bundled MongoDB (`mongodb.enabled`), a complete
connection string in a Secret (`database.uriSecret`), or `database.serviceURI` with
the credentials in `database.secretRef`.
*/}}
{{- define "mzinga.database.envFrom" -}}
{{- if .context.Values.mongodb.enabled -}}
- secretRef:
    name: {{ include "mzinga.mongodb.appSecret" .context }}
{{- else if not .context.Values.database.uriSecret.name -}}
- secretRef:
    name: {{ .context.Values.database.secretRef }}
{{- if .optional }}
    optional: true
{{- end }}
{{- end }}
{{- end }}

{{/* Input: dict "options" <additional options> "optional" <bool> "context" $ */}}
{{- define "mzinga.database.env" -}}
{{- $values := .context.Values -}}
{{- if $values.mongodb.enabled -}}
- name: MONGODB_URI
  value: mongodb://$(username):$(password)@{{ $values.mongodb.name }}.{{ .context.Release.Namespace }}.svc:27017/$(database)?authSource=admin&replicaSet=rs0&{{ .options }}
{{- else if $values.database.uriSecret.name -}}
- name: MONGODB_BASE_URI
  valueFrom:
    secretKeyRef:
      name: {{ $values.database.uriSecret.name }}
      key: {{ $values.database.uriSecret.key }}
      {{- if .optional }}
      optional: true
      {{- end }}
- name: MONGODB_URI
  value: $(MONGODB_BASE_URI)&{{ .options }}
{{- else -}}
- name: MONGODB_URI
  value: mongodb://$(username):$(password)@{{ $values.database.serviceURI }}:27017/$(database)?authSource=admin&{{ .options }}
{{- end -}}
{{- end }}

{{/*
Bundled MongoDB and RabbitMQ (subcharts in charts/). The names match the subcharts' own helpers.
*/}}
{{- define "mzinga.mongodb.appSecret" -}}
{{- default (printf "%s-app" .Values.mongodb.name) .Values.mongodb.existingAppSecret -}}
{{- end }}

{{- define "mzinga.rabbitmq.secret" -}}
{{- default (printf "%s-app" .Values.rabbitmq.name) .Values.rabbitmq.existingSecret -}}
{{- end }}

{{- define "mzinga.rabbitmq.env" -}}
{{- if .Values.rabbitmq.enabled -}}
- name: RABBITMQ_URL
  valueFrom:
    secretKeyRef:
      name: {{ include "mzinga.rabbitmq.secret" . }}
      key: url
{{- end }}
{{- end }}

{{/* Secrets that templates/secrets-job.yaml creates, as a YAML list. */}}
{{- define "mzinga.bundled.secrets" -}}
{{- $list := list -}}
{{- if .Values.mongodb.enabled -}}
{{- if not .Values.mongodb.existingSecret -}}
{{- $list = append $list (dict "name" (printf "%s-root" .Values.mongodb.name) "kind" "mongodb-root") -}}
{{- end -}}
{{- if not .Values.mongodb.existingAppSecret -}}
{{- $list = append $list (dict "name" (include "mzinga.mongodb.appSecret" .) "kind" "mongodb-app" "database" .Values.tenant.name) -}}
{{- end -}}
{{- end -}}
{{- if and .Values.rabbitmq.enabled (not .Values.rabbitmq.existingSecret) -}}
{{- $list = append $list (dict "name" (include "mzinga.rabbitmq.secret" .) "kind" "rabbitmq" "host" .Values.rabbitmq.name) -}}
{{- end -}}
{{- if .Values.kestra.enabled -}}
{{- if not .Values.kestra.existingSecret -}}
{{- $list = append $list (dict "name" (include "mzinga.kestra.internalSecret" .) "kind" "kestra" "username" .Values.kestra.username) -}}
{{- end -}}
{{- $list = append $list (dict "name" (include "mzinga.kestra.credentialsSecret" .) "kind" "empty") -}}
{{- end -}}
{{- toYaml $list -}}
{{- end }}

{{- define "mzinga.bundled.validate" -}}
{{- if and .Values.mongodb.enabled .Values.database.uriSecret.name -}}
  {{- fail "mongodb.enabled and database.uriSecret.name are alternatives: set only one" -}}
{{- end -}}
{{- if and .Values.database.uriSecret.name .Values.database.backup_enabled -}}
  {{- fail "database.backup_enabled needs database.serviceURI: set it to false with database.uriSecret and use your database's own backups" -}}
{{- end -}}
{{- if and .Values.rabbitmq.enabled (hasKey (.Values.credentials.env | default dict) "RABBITMQ_URL") -}}
  {{- fail "rabbitmq.enabled sets RABBITMQ_URL: remove it from credentials.env" -}}
{{- end -}}
{{- end }}
