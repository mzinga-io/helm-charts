# mzinga

![Version: 0.8.0](https://img.shields.io/badge/Version-0.8.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 0.14.0](https://img.shields.io/badge/AppVersion-0.14.0-informational?style=flat-square)

A Helm chart for Kubernetes to deploy an MZinga instance.

**Homepage:** <https://github.com/mzinga-io/mzinga-apps>

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| Newesis Team | <contact@newesis.com> | <https://www.newesis.com/#:~:text=as%2Da%2Dservice-,Our%20People> |

## Source Code

* <https://github.com/mzinga-io/helm-charts>
* <https://github.com/mzinga-io/mzinga-apps>

## Requirements

Kubernetes: `>=1.25.0-0`

| Repository | Name | Version |
|------------|------|---------|
| https://charts.bitnami.com/bitnami | common | 2.41.0 |

## File storage

By default, api and backoffice keep uploaded files on the tenant persistent volume (`storage.provider: local`). To use S3, Azure Blob Storage or Google Cloud Storage, set `storage.provider`, put non-secret settings in `storage.config`, and put credentials in a Secret named by `storage.secretRef`, or use workload identity. The settings are described in the "File Storage" section of the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#file-storage).

The chart refuses credential-like keys (`*SECRET*`, `*ACCOUNT_KEY*`, `*CONNECTION_STRING*`, `*CREDENTIALS*`, ...) and `PAYLOAD_PUBLIC_*` keys in `storage.config`.

Amazon S3 with IRSA:

```yaml
storage:
  provider: s3
  config:
    S3_BUCKET: example-bucket
    S3_REGION: eu-west-1
  serviceAccount:
    create: true
    annotations:
      eks.amazonaws.com/role-arn: arn:aws:iam::[ACCOUNT_ID]:role/[ROLE_NAME]
```

Azure Blob Storage with workload identity:

```yaml
storage:
  provider: azure
  config:
    AZURE_STORAGE_ACCOUNT_NAME: [STORAGE_ACCOUNT]
    AZURE_STORAGE_CONTAINER_NAME: uploads
    AZURE_STORAGE_USE_DEFAULT_CREDENTIAL: "true"
  serviceAccount:
    create: true
    annotations:
      azure.workload.identity/client-id: [CLIENT_ID]
  podLabels:
    azure.workload.identity/use: "true"
```

Google Cloud Storage with a service account key in a Secret (key `GCS_CREDENTIALS`):

```yaml
storage:
  provider: gcs
  config:
    GCS_BUCKET: example-bucket
  secretRef: example-gcs-credentials
```

## Availability

Replicas of api, backoffice, ws and the sample frontend follow `tenant.tier`; sync uses `sync.replicas`. api, backoffice and ws get a HorizontalPodAutoscaler on the pro and ultra tiers:

| Tier | Replicas | HPA (api, backoffice, ws) |
|---|---|---|
| basic | `<workload>.replicas` | none |
| pro | 3 | 3 to 5 |
| ultra | `<workload>.replicas` (5 when empty) | `replicas` to 7 |
| custom | `customTier.minReplicas` | `customTier.minReplicas` to `customTier.maxReplicas`; none when they are equal |

- The tier also selects the backup frequency (basic monthly, pro weekly, ultra daily, custom `customTier.backupFrequency`, daily by default) and the tenant volume `persistence.volumes.<tier>` (claim `<tenant>-pvc-<tier>`). The custom tier requires `persistence.volumes.custom`; switching an existing tenant to it moves the tenant to that new volume, as for any tier change (see `pvc_sync_hook`).
- `<workload>.autoscaling` (`enabled`, `minReplicas`, `maxReplicas`) overrides the tier, for example to autoscale on the basic tier. Targets and `behavior` default to `autoscaling.*`.
- When an HPA manages a Deployment, the chart leaves out `spec.replicas`, so upgrades don't reset the scale.
- Each workload that runs at least 2 replicas gets a PodDisruptionBudget (`maxUnavailable: 1`, `unhealthyPodEvictionPolicy: AlwaysAllow` on Kubernetes 1.27+). Set `podDisruptionBudget.enabled: false` to turn this off.
- Pods are spread across nodes and zones with `ScheduleAnyway` topology spread constraints (`topologySpread`), which are preferences only. `<workload>.topologySpreadConstraints` replaces them for one workload.
- Pods restart when their spec or their ConfigMaps change. Set `rolloutOnEveryUpgrade: true` to restart them on every upgrade, as earlier chart versions did, for example when using mutable image tags such as `latest`.

### Upgrading from earlier chart versions

- With client-side apply, which is the Helm 3 default, the first upgrade removes `spec.replicas` from the HPA-managed Deployments (pro and ultra tiers). Kubernetes then sets them to 1 replica until the HPA scales them back up ([Kubernetes docs](https://kubernetes.io/docs/concepts/workloads/autoscaling/horizontal-pod-autoscale/#migrating-deployments-and-statefulsets-to-horizontal-autoscaling)). Upgrade at a quiet time.
- All pods restart once, because of the new topology spread constraints and annotations.
- On the basic tier, `<workload>.replicas` is now applied; earlier versions always ran 1 replica.
- Pods no longer restart on upgrades that change nothing. Images with mutable tags (an empty `tag` means `latest`) aren't pulled again unless you set `rolloutOnEveryUpgrade: true` or pin the tags.

## Exposure

`exposure.type` selects how api, backoffice, ws, the sample frontend and sync are exposed:

- `ingress` (default): `networking.k8s.io/v1` Ingress resources, as before.
- `gateway`: Gateway API `HTTPRoute` resources (`gateway.networking.k8s.io/v1`) attached to an existing Gateway, with the same hostnames.
- `none`: nothing, for example when routes are managed elsewhere.

### Hostnames

By default the hostnames are `api-<tenant>.<basedns>`, `admin-<tenant>.<basedns>`, `ws-<tenant>.<basedns>`, `sample-fe-<tenant>.<basedns>` and `sync.<basedns>`. Set `<workload>.hostname` to use another name; it can use templates. The hostname is used for the Ingress rule and TLS host, the HTTPRoute, the api and backoffice cookie domain, and the sample frontend's api and ws URLs.

```yaml
api:
  hostname: "api.{{ .Values.tenant.name }}.example.com"
backoffice:
  hostname: admin.example.com
publicServerURL: https://admin.example.com   # backoffice public URL
```

`publicServerURL` (or `backoffice.publicURL`) and `api.publicURL` aren't derived from the hostnames: set them to match.

```yaml
exposure:
  type: gateway
  publicMetrics: false
  gateway:
    parentRefs:
      - name: example-gateway
        namespace: gateway-system
        sectionName: https
ws:
  httpRoute:
    timeouts:
      request: 7200s
```

With `gateway`:

- TLS is terminated on the Gateway listener; certificates aren't managed by this chart. The Gateway must allow routes from the release namespace (`allowedRoutes`).
- The `ingress.annotations` settings (ingress-nginx body size and timeouts) don't apply. Set request size limits and timeouts with your Gateway implementation's policies, or with `<workload>.httpRoute.timeouts` where the implementation supports them.

`exposure.publicMetrics` (default `true`) routes `/metrics` (port 8888) through the Ingress or HTTPRoute. Set it to `false` to keep metrics inside the cluster; the Services still expose port 8888 for in-cluster scraping.

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| basedns | string | `"mzinga.io"` |  |
| containerPort | int | `3000` |  |
| env | string | `"production"` |  |
| graphql_disable_displayground_in_production | string | `"1"` |  |
| tenant.name | string | `"demo"` |  |
| tenant.email | string | `"info@mzinga.io"` |  |
| tenant.env | string | `"prod"` |  |
| tenant.firstName | string | `"sample"` |  |
| tenant.lastName | string | `"tenant"` |  |
| tenant.password | string | `"84b60b91-628b-42e1-adf2-00c12482f27e"` |  |
| tenant.tier | string | `"basic"` | `basic`, `pro`, `ultra` or `custom`. Sets replicas and autoscaling, the backup frequency and the tenant volume (`persistence.volumes.<tier>`). `custom` uses the `customTier` settings. |
| tenant.site.title | string | `"Demo frontend"` |  |
| tenant.site.titleSuffix | string | `"Demo frontend"` |  |
| tenant.site.description | string | `"Demo frontend"` |  |
| tenant.site.topCardList.title | string | `"Our Services"` |  |
| tenant.site.topCardList.tag | string | `"services"` |  |
| tenant.site.bottomCardList.title | string | `"Our People"` |  |
| tenant.site.bottomCardList.tag | string | `"people"` |  |
| tenant.site.topPage.title | string | `"About Us"` |  |
| tenant.site.topPage.slug | string | `"about-us"` |  |
| tenant.site.topPage.uri | string | `"/about-us"` |  |
| tenant.site.formPage.title | string | `"Contact Us"` |  |
| tenant.site.formPage.slug | string | `"contact-us"` |  |
| tenant.site.formPage.uri | string | `"/contact-us"` |  |
| nodePool.priority | string | `"Regular"` |  |
| nodePool.spot.tolerations[0].key | string | `"kubernetes.azure.com/scalesetpriority"` |  |
| nodePool.spot.tolerations[0].operator | string | `"Equal"` |  |
| nodePool.spot.tolerations[0].value | string | `"spot"` |  |
| nodePool.spot.tolerations[0].effect | string | `"NoSchedule"` |  |
| customTier | object | `{"backupFrequency":"daily","maxReplicas":null,"minReplicas":null}` | Settings for `tenant.tier: custom`. Like the other tiers, it uses its own volume, `persistence.volumes.custom` (claim `<tenant>-pvc-custom`). |
| customTier.minReplicas | int | `nil` | Replicas of api, backoffice, ws and the sample frontend (required for the custom tier). |
| customTier.maxReplicas | int | `nil` | api, backoffice and ws autoscale up to this many replicas when it is higher than `minReplicas`; when they are equal the replica count is fixed (required for the custom tier). |
| customTier.backupFrequency | string | `"daily"` | Database backup frequency: `daily`, `weekly` or `monthly`. |
| secret | string | `"cd9a7f30-e078-45fc-b6d2-9e4ebf6420ae"` |  |
| sendgridApiKey | string | `""` |  |
| publicServerURL | string | `"https://admin-demo.mzinga.io"` |  |
| cron_jobs.extensibility | string | `"ce-enabler"` |  |
| cron_jobs.scheduler | string | `"time-based-executions"` |  |
| cron_jobs.tolerations | list | `[]` |  |
| database.secretRef | string | `"mzinga-users-creds"` |  |
| database.serviceURI | string | `"mongodb-psmdb-db-newesis.mongodb.svc.cluster.local"` |  |
| database.additionalOptions.api | string | `"readPreference=secondary"` |  |
| database.additionalOptions.backoffice | string | `"readPreference=primary"` |  |
| database.additionalOptions.ws | string | `"readPreference=secondary"` |  |
| database.backup_enabled | bool | `true` |  |
| database.cron_jobs.username | string | `"backup"` |  |
| database.cron_jobs.password | string | `"backup123456"` |  |
| database.cron_jobs.configmap_scripts | string | `"mzinga-db-jobs-scripts"` |  |
| database.cron_jobs.secret | string | `"mzinga-db-jobs-secret"` |  |
| database.cron_jobs.azure_storage.account | string | `""` |  |
| database.cron_jobs.azure_storage.container | string | `""` |  |
| database.cron_jobs.azure_storage.prefix | string | `""` |  |
| database.cron_jobs.azure_storage.credentials_key | string | `""` |  |
| database.cron_jobs.backup | string | `"mzinga-db-backup-job"` |  |
| database.cron_jobs.restore | string | `"mzinga-db-restore-job"` |  |
| database.cron_jobs.scheduled_hour | int | `2` |  |
| database.cron_jobs.tolerations | list | `[]` |  |
| first_user_hook.name | string | `"mzinga-first-user"` |  |
| first_user_hook.debug | bool | `false` |  |
| first_user_hook.tolerations | list | `[]` |  |
| pvc_sync_hook.name | string | `"mzinga-pvc-sync"` |  |
| pvc_sync_hook.debug | bool | `false` |  |
| pvc_sync_hook.enabled | bool | `false` |  |
| pvc_sync_hook.tolerations | list | `[]` |  |
| copy_files_hook.enabled | bool | `false` |  |
| copy_files_hook.name | string | `"mzinga-copy-files"` |  |
| copy_files_hook.debug | bool | `false` |  |
| copy_files_hook.azuredevops_pat | string | `""` |  |
| copy_files_hook.tolerations | list | `[]` |  |
| scheduler.name | string | `"mzinga-scheduler"` |  |
| scheduler.debug | bool | `true` |  |
| common.enabled | bool | `true` |  |
| common.name | string | `"mzinga-common"` |  |
| backoffice.name | string | `"mzinga-bo"` |  |
| backoffice.hostname | string | `""` | Public hostname. Empty: `admin-<tenant>.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| backoffice.replicas | int | `1` |  |
| backoffice.image.repository | string | `"mzinga/payload/gh/backoffice"` |  |
| backoffice.image.tag | string | `""` | Image tag. Empty: the chart `appVersion` (the mzinga-apps release this chart version ships). |
| backoffice.image.registry | string | `"newesissrl.azurecr.io"` |  |
| backoffice.publicURL | string | `""` |  |
| backoffice.tolerations | list | `[]` |  |
| backoffice.ingress.class | string | `"nginx"` | Name of the ingress class that will be used when creating backoffice ingress resource. |
| backoffice.ingress.annotations."cert-manager.io/cluster-issuer" | string | `"letsencrypt-production"` |  |
| backoffice.ingress.annotations."kubernetes.io/ingress.allow-http" | string | `"false"` |  |
| backoffice.ingress.annotations."kubernetes.io/tls-acme" | string | `"true"` |  |
| backoffice.ingress.annotations."nginx.ingress.kubernetes.io/proxy-body-size" | string | `"100m"` |  |
| backoffice.affinity | object | `{}` | Affinities for MZinga backoffice service |
| backoffice.resources.requests.memory | string | `"250Mi"` |  |
| backoffice.resources.requests.cpu | float | `0.5` |  |
| backoffice.resources.limits.memory | string | `"500Mi"` |  |
| backoffice.resources.limits.cpu | int | `1` |  |
| backoffice.customization.PAYLOAD_PUBLIC_CUSTOM_ICON_SRC | string | `"https://via.placeholder.com/32x32/008000"` |  |
| backoffice.customization.PAYLOAD_PUBLIC_CUSTOM_LOGO_SRC | string | `"https://via.placeholder.com/180x180/FFFF00"` |  |
| backoffice.customization.PAYLOAD_PUBLIC_DISABLED_ENTITIES_SLUGS | string | `"organizations,projects,environments,assets"` |  |
| backoffice.customization.PAYLOAD_PUBLIC_DISABLE_LOCAL_STRATEGY | string | `"0"` |  |
| backoffice.customization.PAYLOAD_PUBLIC_API_KEY_SELF_SERVICE_ROLES | string | `""` | API keys: comma-separated roles whose users can enable, disable and change their own API key, e.g. `editor`. Empty (default): only admins manage API keys. Admins can always manage every user's key; a listed role only its own. A key works only while its user's "Enable API Key" is ticked. Set the same value in `api.customization`. |
| backoffice.otel_log_level | string | `""` |  |
| backoffice.otel_console_exporter | string | `"1"` |  |
| backoffice.autoscaling | object | `{"enabled":null,"maxReplicas":null,"minReplicas":null}` | HPA settings. Empty values use the tenant tier defaults: pro 3-5 replicas, ultra `replicas`-7, basic no HPA. Set `enabled: true` and `maxReplicas` to autoscale on the basic tier. |
| backoffice.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| backoffice.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| api.name | string | `"mzinga-api"` |  |
| api.hostname | string | `""` | Public hostname. Empty: `api-<tenant>.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| api.replicas | int | `1` |  |
| api.image | object | `{"registry":"newesissrl.azurecr.io","repository":"mzinga/payload/gh/api","tag":""}` | Image specification for MZinga api. |
| api.image.tag | string | `""` | Image tag. Empty: the chart `appVersion` (the mzinga-apps release this chart version ships). |
| api.publicURL | string | `""` |  |
| api.api_key | string | `""` |  |
| api.tolerations | list | `[]` |  |
| api.ingress.class | string | `"nginx"` | Name of the ingress class that will be used when creating api ingress resource. |
| api.ingress.annotations."cert-manager.io/cluster-issuer" | string | `"letsencrypt-production"` |  |
| api.ingress.annotations."kubernetes.io/ingress.allow-http" | string | `"false"` |  |
| api.ingress.annotations."kubernetes.io/tls-acme" | string | `"true"` |  |
| api.ingress.annotations."nginx.ingress.kubernetes.io/proxy-body-size" | string | `"100m"` |  |
| api.affinity | object | `{}` | Affinities for MZinga api service |
| api.resources.requests.memory | string | `"250Mi"` |  |
| api.resources.requests.cpu | float | `0.5` |  |
| api.resources.limits.memory | string | `"500Mi"` |  |
| api.resources.limits.cpu | int | `1` |  |
| api.customization.PAYLOAD_PUBLIC_DISABLED_ENTITIES_SLUGS | string | `"organizations,projects,environments,assets"` |  |
| api.customization.PAYLOAD_PUBLIC_API_KEY_SELF_SERVICE_ROLES | string | `""` | API keys: comma-separated roles whose users can enable, disable and change their own API key, e.g. `editor`. Empty (default): only admins manage API keys. Admins can always manage every user's key; a listed role only its own. A key works only while its user's "Enable API Key" is ticked. Set the same value in `backoffice.customization`. |
| api.otel_log_level | string | `""` |  |
| api.otel_console_exporter | string | `"1"` |  |
| api.autoscaling | object | `{"enabled":null,"maxReplicas":null,"minReplicas":null}` | HPA settings. Empty values use the tenant tier defaults: pro 3-5 replicas, ultra `replicas`-7, basic no HPA. Set `enabled: true` and `maxReplicas` to autoscale on the basic tier. |
| api.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| api.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| storage | object | `{"config":{},"podLabels":{},"provider":"local","secretRef":"","serviceAccount":{"annotations":{},"create":false,"name":""}}` | Where api and backoffice store uploaded files. See "File Storage" in the mzinga-apps README. |
| storage.provider | string | `"local"` | `local` (the tenant persistent volume), `s3`, `azure` or `gcs`. |
| storage.config | object | `{}` | Non-secret settings, passed as environment variables to api and backoffice, e.g. S3_BUCKET, S3_REGION, AZURE_STORAGE_CONTAINER_NAME, GCS_BUCKET, STORAGE_SIGNED_URL_EXPIRES_SECONDS. Credentials are rejected here: put them in the Secret named by `secretRef`. |
| storage.secretRef | string | `""` | Name of an existing Secret with storage credentials, loaded with envFrom (e.g. S3_ACCESS_KEY_ID and S3_SECRET_ACCESS_KEY, AZURE_STORAGE_CONNECTION_STRING, GCS_CREDENTIALS). Leave empty when using workload identity. |
| storage.serviceAccount.create | bool | `false` | Create a service account for api and backoffice (for IRSA, GKE or Azure workload identity). |
| storage.serviceAccount.name | string | `""` | Service account to create or use. Defaults to `<release>-storage` when `create` is true. |
| storage.serviceAccount.annotations | object | `{}` | Annotations for the created service account, e.g. `eks.amazonaws.com/role-arn`, `iam.gke.io/gcp-service-account` or `azure.workload.identity/client-id`. |
| storage.podLabels | object | `{}` | Extra labels for api and backoffice pods, e.g. `azure.workload.identity/use: "true"`. |
| ws.enabled | bool | `false` | Enable WebSocket deployment |
| ws.name | string | `"mzinga-ws"` |  |
| ws.hostname | string | `""` | Public hostname. Empty: `ws-<tenant>.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| ws.replicas | int | `1` |  |
| ws.image.repository | string | `"mzinga/payload/ws-service"` |  |
| ws.image.tag | string | `""` |  |
| ws.image.registry | string | `"newesissrl.azurecr.io"` |  |
| ws.publicURL | string | `""` |  |
| ws.tolerations | list | `[]` |  |
| ws.ingress.annotations."cert-manager.io/cluster-issuer" | string | `"letsencrypt-production"` |  |
| ws.ingress.annotations."kubernetes.io/ingress.allow-http" | string | `"false"` |  |
| ws.ingress.annotations."kubernetes.io/ingress.class" | string | `"nginx"` |  |
| ws.ingress.annotations."kubernetes.io/tls-acme" | string | `"true"` |  |
| ws.ingress.annotations."nginx.ingress.kubernetes.io/proxy-body-size" | string | `"100m"` |  |
| ws.ingress.annotations."nginx.ingress.kubernetes.io/proxy-read-timeout" | string | `"7200"` |  |
| ws.ingress.annotations."nginx.ingress.kubernetes.io/proxy-send-timeout" | string | `"7200"` |  |
| ws.affinity | object | `{}` | Affinities for MZinga websocket service |
| ws.resources.requests.memory | string | `"250Mi"` |  |
| ws.resources.requests.cpu | float | `0.5` |  |
| ws.resources.limits.memory | string | `"500Mi"` |  |
| ws.resources.limits.cpu | int | `1` |  |
| ws.customization | object | `{}` |  |
| ws.otel_log_level | string | `""` |  |
| ws.otel_console_exporter | string | `"1"` |  |
| ws.autoscaling | object | `{"enabled":null,"maxReplicas":null,"minReplicas":null}` | HPA settings. Empty values use the tenant tier defaults: pro 3-5 replicas, ultra `replicas`-7, basic no HPA. Set `enabled: true` and `maxReplicas` to autoscale on the basic tier. |
| ws.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| ws.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| sampleFrontend.enabled | bool | `false` | Enable sample frontend for MZinga |
| sampleFrontend.name | string | `"mzinga-sample-fe"` |  |
| sampleFrontend.hostname | string | `""` | Public hostname. Empty: `sample-fe-<tenant>.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| sampleFrontend.replicas | int | `1` |  |
| sampleFrontend.image.repository | string | `"mzinga/payload/sample-frontend"` |  |
| sampleFrontend.image.tag | string | `""` |  |
| sampleFrontend.image.registry | string | `"newesissrl.azurecr.io"` |  |
| sampleFrontend.ingress.class | string | `"nginx"` | Name of the ingress class that will be used when creating frontend ingress resource. |
| sampleFrontend.ingress.annotations."cert-manager.io/cluster-issuer" | string | `"letsencrypt-production"` |  |
| sampleFrontend.ingress.annotations."kubernetes.io/ingress.allow-http" | string | `"false"` |  |
| sampleFrontend.ingress.annotations."kubernetes.io/tls-acme" | string | `"true"` |  |
| sampleFrontend.tolerations | list | `[]` |  |
| sampleFrontend.affinity | object | `{}` | Affinities for MZinga frontend service |
| sampleFrontend.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| sampleFrontend.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| sync.enabled | bool | `false` |  |
| sync.name | string | `"mzinga-to-zitadel"` |  |
| sync.hostname | string | `""` | Public hostname. Empty: `sync.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| sync.replicas | int | `1` |  |
| sync.env | string | `"prod"` |  |
| sync.image.repository | string | `"mzinga-to-zitadel"` |  |
| sync.image.tag | string | `""` |  |
| sync.image.registry | string | `"newesissrl.azurecr.io"` |  |
| sync.otel.disableTracing | string | `"0"` |  |
| sync.otel.consoleExporter | string | `"1"` |  |
| sync.otel.logLevel | string | `"debug"` |  |
| sync.mzinga.apiKey | string | `""` |  |
| sync.repository.baseUrl | string | `"https://dev.azure.com/newesis/Code%20Name%20MZinga"` |  |
| sync.repository.instancesUrl | string | `"/_apis/git/repositories/infrastructure/items?download=false&api-version=7.1-preview.1&scopePath=/__instances__/mzinga-prod.tfvars.json"` |  |
| sync.repository.commitsUrl | string | `"/_apis/git/repositories/infrastructure/commits?searchCriteria.%24top=1&searchCriteria.itemVersion.version=main&api-version=7.1-preview.1"` |  |
| sync.repository.pushesUrl | string | `"/_apis/git/repositories/infrastructure/pushes?api-version=7.1-preview.2"` |  |
| sync.repository.queueUrl | string | `"/_apis/pipelines/59/runs?api-version=7.1-preview.1"` |  |
| sync.repository.pat | string | `""` |  |
| sync.zitadel.bearerToken | string | `""` |  |
| sync.nodePool.priority | string | `"Regular"` |  |
| sync.nodePool.spot.tolerations[0].key | string | `"kubernetes.azure.com/scalesetpriority"` |  |
| sync.nodePool.spot.tolerations[0].operator | string | `"Equal"` |  |
| sync.nodePool.spot.tolerations[0].value | string | `"spot"` |  |
| sync.nodePool.spot.tolerations[0].effect | string | `"NoSchedule"` |  |
| sync.resources.requests.memory | string | `"250Mi"` |  |
| sync.resources.requests.cpu | float | `0.5` |  |
| sync.resources.limits.memory | string | `"500Mi"` |  |
| sync.resources.limits.cpu | int | `1` |  |
| sync.tolerations | list | `[]` |  |
| sync.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].key | string | `"mzinga.io/tenants"` |  |
| sync.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].operator | string | `"In"` |  |
| sync.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].values[0] | string | `"true"` |  |
| sync.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| sync.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| zitadel_database.name | string | `"zitadel-db"` |  |
| zitadel_database.backup_enabled | bool | `false` |  |
| zitadel_database.secret | string | `"zitadel-database-jobs-secret"` |  |
| zitadel_database.configmap_scripts | string | `"zitadel-db-jobs-scripts"` |  |
| zitadel_database.psql_host | string | `"postgresql-hl.zitadel"` |  |
| zitadel_database.psql_port | string | `"5432"` |  |
| zitadel_database.psql_postgres_user | string | `"postgres"` |  |
| zitadel_database.psql_postgres_password | string | `"postgres"` |  |
| zitadel_database.debug | bool | `true` |  |
| zitadel_database.tolerations | list | `[]` |  |
| telemetry.tempo_service_name | string | `"tempo.monitoring"` |  |
| telemetry.exporter_otlp_endpoint | string | `"http://opentelemetry-collector-mzinga.monitoring:4318"` |  |
| rolloutOnEveryUpgrade | bool | `false` | Recreate every pod on every upgrade, even when nothing changed (the chart's former behaviour). Otherwise pods restart only when their spec or their ConfigMaps change. |
| exposure | object | `{"gateway":{"annotations":{},"labels":{},"parentRefs":[]},"publicMetrics":true,"type":"ingress"}` | How api, backoffice, ws, sampleFrontend and sync are exposed outside the cluster. |
| exposure.type | string | `"ingress"` | `ingress` (networking.k8s.io/v1 Ingress), `gateway` (Gateway API HTTPRoute) or `none`. |
| exposure.publicMetrics | bool | `true` | Route `/metrics` (port 8888) through the Ingress or HTTPRoute. Set to false to keep metrics reachable only inside the cluster. |
| exposure.gateway.parentRefs | list | `[]` | Gateways the HTTPRoutes attach to, required when `type` is `gateway`. TLS is terminated on the Gateway listener, e.g. `[{name: example-gateway, namespace: gateway-system, sectionName: https}]`. |
| exposure.gateway.labels | object | `{}` | Labels for every HTTPRoute. |
| exposure.gateway.annotations | object | `{}` | Annotations for every HTTPRoute. |
| autoscaling | object | `{"behavior":{},"targetCPUUtilizationPercentage":50,"targetMemoryUtilizationPercentage":null}` | Defaults for the HorizontalPodAutoscalers of api, backoffice and ws. |
| autoscaling.targetCPUUtilizationPercentage | int | `50` | Target average CPU utilization, in percent of the CPU request. |
| autoscaling.targetMemoryUtilizationPercentage | int | `nil` | Target average memory utilization, in percent of the memory request. Empty: not used. |
| autoscaling.behavior | object | `{}` | HPA `behavior` (scale up and down policies). |
| podDisruptionBudget.enabled | bool | `true` | Create a PodDisruptionBudget for each workload that runs at least 2 replicas. |
| podDisruptionBudget.maxUnavailable | int | `1` | Pods of a workload that may be unavailable during voluntary disruptions such as node drains. |
| podDisruptionBudget.unhealthyPodEvictionPolicy | string | `"AlwaysAllow"` | Allows evicting pods that aren't ready, so they don't block node drains (Kubernetes 1.27+). |
| topologySpread.enabled | bool | `true` | Spread the pods of each workload across nodes and zones. |
| topologySpread.topologyKeys | list | `["kubernetes.io/hostname","topology.kubernetes.io/zone"]` | Topology domains to spread across. Zones only apply to clusters with zone labels. |
| topologySpread.maxSkew | int | `1` |  |
| topologySpread.whenUnsatisfiable | string | `"ScheduleAnyway"` | `ScheduleAnyway` is a preference: pods still start on single-node or single-zone clusters. |
| tolerations | list | `[]` |  |
| storageClasses | object | `{"aws":{},"azure":{},"google":{}}` | Storage classes to be created for MZinga deployment. |
| storageClasses.azure | object | `{}` | Storage classes to use Azure file shares. Refer to this documentation: https://learn.microsoft.com/en-us/azure/aks/azure-csi-files-storage-provision |
| storageClasses.aws | object | `{}` | Storage classes to use AWS Elastic File system. refer to this documentation: https://aws.amazon.com/blogs/containers/introducing-efs-csi-dynamic-provisioning/ |
| storageClasses.google | object | `{}` | Storage classes to use Google Filestore. refer to this documentation: https://cloud.google.com/filestore/docs/csi-driver#storage-class |
| persistence | object | `{"volumes":{"basic":{"capacity":"10Gi","mountOptions":["dir_mode=0777","file_mode=0777","uid=1000","gid=1000","mfsymlinks","nobrl"],"reclaimPolicy":"Retain"}}}` | Persistence section describe which volumes and claims will be created |
| persistence.volumes | object | `{"basic":{"capacity":"10Gi","mountOptions":["dir_mode=0777","file_mode=0777","uid=1000","gid=1000","mfsymlinks","nobrl"],"reclaimPolicy":"Retain"}}` | Volumes specification |
