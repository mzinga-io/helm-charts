# mzinga

![Version: 2.8.6](https://img.shields.io/badge/Version-2.8.6-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: 2.7.0](https://img.shields.io/badge/AppVersion-2.7.0-informational?style=flat-square)

A Helm chart to deploy a Mzinga instance (mzinga-apps) on Kubernetes.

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
|  | mongodb | 1.0.0 |
|  | rabbitmq | 1.0.0 |

## Overview

Deploys one Mzinga instance ([mzinga-apps](https://github.com/mzinga-io/mzinga-apps)): the API, the backoffice (admin panel), the optional real-time service (`ws`), and optionally the sync service and, for [minimal setups](#mongodb-and-rabbitmq), a MongoDB replica set and RabbitMQ. It can also install [Kestra](#kestra), which runs Mzinga's pipelines (off by default). With apps 2.6 it can turn on [AI assistants](#ai-assistants-mcp) and [privileged identity management](#privileged-identity-management), both off by default. Images come from `ghcr.io/mzinga-io/mzinga-api` and `ghcr.io/mzinga-io/mzinga-backoffice`; with `tag` empty, each uses the chart's `appVersion`.

📖 **Documentation:** [docs.mzinga.io](https://docs.mzinga.io), in particular [Helm chart](https://docs.mzinga.io/run/helm-chart), [Upgrading to Apps 2.0](https://docs.mzinga.io/upgrading/upgrading-mzinga-apps-2.0) and [Versions and support](https://docs.mzinga.io/upgrading/versions-and-support).

```console
helm repo add mzingaio https://mzinga-io.github.io/helm-charts
helm install example mzingaio/mzinga --set secret=[RANDOM_SECRET] -f my-values.yaml
```

Chart 2.x needs mzinga-apps 2.x. Charts 1.x and 0.x no longer receive updates, security fixes included.

## File storage

By default, api and backoffice keep uploaded files on the tenant persistent volume (`storage.provider: local`). To use S3, Azure Blob Storage or Google Cloud Storage, set `storage.provider`, put non-secret settings in `storage.config`, and put credentials in a Secret named by `storage.secretRef`, or use workload identity. The settings are described in the "File Storage" section of the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#file-storage).

The chart refuses credential-like keys (`*SECRET*`, `*ACCOUNT_KEY*`, `*CONNECTION_STRING*`, `*CREDENTIALS*`, ...) and `MZINGA_PUBLIC_*` or `PAYLOAD_PUBLIC_*` keys in `storage.config`.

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

## Credentials

api and backoffice load their credentials from a Secret with `envFrom`, not from the common ConfigMap. By default the chart creates `<common.name>-credentials` (`mzinga-common-credentials`) from the same values as before: `secret` (`MZINGA_SECRET`) and `sendgridApiKey` (`SENDGRID_API_KEY`).

The chart ships no default credentials. Set `secret` (or `credentials.existingSecret`), `tenant.password` while the local login is enabled, `database.cron_jobs.password` while `database.backup_enabled` is true, and `zitadel_database.psql_postgres_password` while `zitadel_database.backup_enabled` is true; rendering fails with a message when one of them is missing. Releases that relied on the defaults of earlier chart versions must now set the same values explicitly: changing `secret` logs every user out and makes data encrypted with the old value unreadable.

Other secret variables, such as `RABBITMQ_URL` or `HOOKSURL_*` URLs with tokens, can go in `credentials.env` instead of `api.customization`:

```yaml
credentials:
  env:
    RABBITMQ_URL: amqp://[USER]:[PASSWORD]@rabbitmq.example:5672
```

To manage the Secret outside the chart (External Secrets, Sealed Secrets, a CSI driver), create it with `MZINGA_SECRET` (or the 0.x name `PAYLOAD_SECRET`), `SENDGRID_API_KEY` and any other variables, and set:

```yaml
credentials:
  existingSecret: example-mzinga-credentials
```

The chart then ignores `secret`, `sendgridApiKey` and `credentials.env`. Pods don't restart when an existing Secret changes: restart api and backoffice after a rotation.

The sync service (`sync.enabled`) works the same way: `sync.mzinga.apiKey`, `sync.repository.pat` and `sync.zitadel.bearerToken` go into `<sync.name>-credentials`, or set `sync.existingSecret` to a Secret with `MZINGA_API_KEY`, `REPOSITORY_PAT` and `ZITADEL_BEARER_TOKEN`.

Upgrading rolls api, backoffice and sync once. Don't change the value of `secret` while moving it: Mzinga uses it for sessions and to derive encryption keys.

## MongoDB and RabbitMQ

Mzinga needs a MongoDB replica set, and RabbitMQ if you publish events to it.

> **Recommended: a managed service, or a MongoDB and RabbitMQ run by an operator** (for example MongoDB Atlas, the [Percona Operator for MongoDB](https://docs.percona.com/percona-operator-for-mongodb/) and the [RabbitMQ Cluster Operator](https://www.rabbitmq.com/kubernetes/operator/operator-overview)). They take care of upgrades, scaling, backups and recovery.
>
> The MongoDB and RabbitMQ that this chart can install are **designed for minimal setups, testing and small volumes**. They are off by default.

### Your own MongoDB and RabbitMQ

In the same cluster, with user name, password and database in a Secret (keys `username`, `password`, `database`):

```yaml
database:
  serviceURI: mongodb.example.svc.cluster.local
  secretRef: example-mongodb
```

With a complete connection string, for example MongoDB Atlas (`mongodb+srv://`), another port or TLS options:

```yaml
database:
  backup_enabled: false # it needs serviceURI: use your database's own backups
  uriSecret:
    name: example-mongodb # mongodb+srv://[USER]:[PASSWORD]@[HOST]/[DATABASE]?retryWrites=true
    key: uri
```

This needs mzinga-apps 2.2.2 or later: before it, a pod with a `mongodb+srv://` address or several hosts never becomes ready. The connection string must name the database and have at least one option: the chart adds `database.additionalOptions` to it with `&`.

For RabbitMQ, put `RABBITMQ_URL` in the Secret named by `credentials.existingSecret` or `events.secretRef`.

### Installed by the chart

```yaml
mongodb:
  enabled: true
rabbitmq:
  enabled: true
```

| | MongoDB | RabbitMQ |
|---|---|---|
| What | A replica set of three members, on different nodes when possible (`mongodb.replicas: 1` for a test) | One instance |
| Storage | One volume per member, `mongodb.persistence.size` | One volume, `rabbitmq.persistence.size`: durable queues survive a restart |
| Image | Official `mongo` | Official `rabbitmq` with the management plugin (port 15672, inside the cluster only) |
| Credentials | `mongodb-root` and `mongodb-app` Secrets, or your own (`mongodb.existingSecret`, `mongodb.existingAppSecret`) | `rabbitmq-app` Secret, or your own (`rabbitmq.existingSecret`) |
| Backup | Daily `mongodump`, the last 7 are kept on a volume of their own | None |

- **Connections are set for you.** `database.serviceURI`, `database.secretRef`, `database.backup_enabled` and `RABBITMQ_URL` are not needed.
- **Credentials** are generated by a hook Job when the Secrets are missing (Argo CD: PreSync), and never changed afterwards. Helm doesn't own these Secrets: `helm uninstall` leaves them and the volumes. Keep them together, because the data can only be opened with them.
- **The backup is in the same cluster.** Copy the dumps elsewhere if they must survive it.
- **While RabbitMQ restarts,** events are not delivered. The [outbox](#event-delivery) sends them afterwards.
- **What it doesn't do:** upgrades to a new major version, TLS, growing volumes, more than one RabbitMQ, moving data to or from another MongoDB. Don't turn it on or off for an instance that already has data: Mzinga would start on an empty database.
- **Upgrades to a new image** restart the members one at a time.
- **Startup migrations** run in the pods, not in the hook Job, because the database may not exist yet when the hook runs.
- **MongoDB's licence:** the `mongo` image is MongoDB Community Server, under the [SSPL](https://www.mongodb.com/legal/licensing/server-side-public-license), which is not an OSI-approved open source licence. The chart only refers to the image; nothing is pulled unless you enable it.

### Network policies

The chart comes with [NetworkPolicies](https://kubernetes.io/docs/concepts/services-networking/network-policies/) for the MongoDB and RabbitMQ it installs, on by default: only Mzinga, and the clients you add, can connect to them. **We recommend a cluster whose network plugin enforces them** (for example Cilium or Calico). They are not required: without that support, Kubernetes accepts them, they have no effect, and everything works the same.

On a cluster that enforces them, let your own clients in, for example a service that consumes events:

```yaml
rabbitmq:
  networkPolicy:
    extraFrom:
      - podSelector: {matchLabels: {app: my-consumer}}
```

Set `mongodb.networkPolicy.enabled` or `rabbitmq.networkPolicy.enabled` to `false` to manage the rules yourself.

### Restore a backup

To restore a dump of the bundled MongoDB, scale the Mzinga Deployments to zero first, then run `restore.sh` in a Job made from the backup CronJob. Without a file name it lists the dumps.

```console
kubectl -n [NAMESPACE] create job mongodb-restore --from=cronjob/mongodb-backup --dry-run=client -o json \
  | jq '.spec.template.spec.containers[0].command = ["bash", "/scripts/restore.sh", "[FILE]"]' \
  | kubectl -n [NAMESPACE] apply -f -
```

It replaces every collection in the dump. Collections created after it stay.

## Kestra

> **Off by default.** An official feature from mzinga-apps 2.5; in 2.3 and 2.4 it was a preview.

[Kestra](https://kestra.io) runs the pipelines that you create in Mzinga. Users work in Mzinga. Kestra has no hostname of its own: the backoffice shows its pages under `/kestra`, to look at a pipeline's runs and to start one by hand.

```yaml
kestra:
  enabled: true
```

This installs Kestra ([mzinga-kestra](https://github.com/mzinga-io/mzinga-kestra-plugin): Kestra 2.0 with the plugins Mzinga uses) and a PostgreSQL for its data. Plan for about 1.2 GB more memory.

An administrator activates a pipeline in Mzinga; Mzinga then creates its flow in Kestra and keeps it up to date, also after Kestra has lost its data. Events reach Kestra through Mzinga's [outbox relay](#outbox-relay), so they wait while Kestra is down.

- **Storage:** Kestra's files and the PostgreSQL backups go on the tenant volume (claim `<tenant>-pvc-<tenant.tier>`), in `kestra/`. The volume must be `ReadWriteMany`, like for Mzinga itself. PostgreSQL has a volume of its own.
- **Backup:** a daily `pg_dump`, the last 7 are kept (`kestra.postgresql.backup`). It is in the same cluster: copy the dumps elsewhere if they must survive it. [Restore a dump](#restore-kestras-database).
- **Rights:** Mzinga can restart Kestra and change the Secret with the pipeline credentials (`kestra-credentials`), nothing else of Kestra. This needs `restart.enabled` or `storage.serviceAccount`. Kestra has no access to the Kubernetes API.
- **Kestra's pages:** Mzinga passes them on only to logged-in users with the role `admin` or `pipelines-admin`, and refuses changes to flows. If you route single paths to the backoffice, add `/kestra`.
- **Queues and topics:** each active pipeline that listens to a RabbitMQ queue or a Kafka topic keeps a Kestra thread busy. Mzinga accepts 12 of them with the default `kestra.workerThreads`; raise it for more. Pipelines started by events, schedules or by hand don't count.
- **Size:** an event can be up to 10 MB.
- **Generated passwords:** the hook Job creates the `kestra-internal` Secret when it is missing and never changes it. Helm doesn't own it: `helm uninstall` leaves it and the PostgreSQL volume. Keep them together.

To use a Secret of your own, set `kestra.existingSecret`. Its keys:

| Key | Value |
|---|---|
| `username` | An email address |
| `password` | At least 8 characters, with a capital letter and a digit |
| `mzinga-api-key` | At least 16 characters; Kestra's calls to Mzinga use it |
| `encryption-key` | 32 random bytes in base64 (`openssl rand -base64 32`). Tokens that a run receives are stored encrypted with it: keep it, or older runs can't be read |
| `postgres-password` | Only for the PostgreSQL installed by the chart |

### Restore Kestra's database

Pipelines and credentials aren't in this database: they are in Mzinga and in the Secret `kestra-credentials`, and Mzinga sends all flows again to an empty Kestra. A restore brings back the runs and their logs. It replaces what is in the database now.

```bash
kubectl -n [NAMESPACE] logs job/[LAST_BACKUP_JOB]   # lists the dumps
kubectl -n [NAMESPACE] scale deployment kestra --replicas=0
kubectl -n [NAMESPACE] create job kestra-restore --from=cronjob/kestra-postgresql-backup --dry-run=client -o json \
  | jq '.spec.template.spec.containers[0].command = ["pg_restore", "-h", "kestra-postgresql", "-U", "kestra", "-d", "kestra", "--clean", "--if-exists", "--single-transaction", "--exit-on-error", "/backups/[FILE]"]' \
  | kubectl apply -f -
kubectl -n [NAMESPACE] wait --for=condition=complete job/kestra-restore --timeout=10m
kubectl -n [NAMESPACE] scale deployment kestra --replicas=1
```

When the restore fails, the database stays as it was. With Argo CD, turn off self-healing for the time of the restore, or it starts Kestra again.

### An existing PostgreSQL

For example Amazon Aurora or Google Cloud SQL, PostgreSQL 14 or later. The database must exist and belong to the user; superuser rights are not needed. Tested with a PostgreSQL in a container, not yet with a managed service.

```yaml
kestra:
  enabled: true
  postgresql:
    enabled: false
  externalDatabase:
    host: db.example.com
    database: kestra
    username: kestra
    existingSecret: example-kestra-db # key `password`
    sslMode: verify-full
    caSecret:
      name: example-db-ca # key `ca.crt`
    cidrs: [10.20.0.0/16] # where the database is
```

Backups are up to you. Choose before the first pipeline: the chart doesn't move data from one PostgreSQL to the other.

### What pipelines can reach

Pipelines send requests to addresses that users enter. Two things keep them away from the services inside your cluster:

- **Refused addresses:** Kestra refuses HTTP requests to private, loopback and link-local addresses, also when a name resolves to one (`kestra.http.deniedAddresses`). It covers HTTP requests only, not Kafka or RabbitMQ connections, and not the AI, cloud storage and data lake steps: there only an `admin` can enter a server's address. With network policies on, an AI server inside the network also needs `kestra.networkPolicy.extraEgress`. There is no list of exceptions. To allow an internal address, replace the range it belongs to with narrower ones.
- **Network policies:** only Mzinga reaches Kestra, and only Kestra and its backup reach the bundled PostgreSQL. Kestra reaches Mzinga, its database, DNS, the RabbitMQ installed by this chart and addresses outside the cluster. Open the rest with `kestra.networkPolicy.rabbitmq` and `kestra.networkPolicy.extraEgress`.

**We recommend a cluster whose network plugin enforces [NetworkPolicies](https://kubernetes.io/docs/concepts/services-networking/network-policies/)** (for example Cilium or Calico). They are not required: without that support, Kubernetes accepts them, they have no effect, and everything else works the same.

## Rolling restart

With `restart.enabled` (default), the chart gives api and backoffice a ServiceAccount (`<release>-mzinga`) bound to a Role that can only `get` and `patch` the Mzinga Deployments (api, backoffice, and ws, the dedicated scheduler and the dedicated relay when they are deployed), and passes their names in `MZINGA_RESTART_DEPLOYMENTS`. Mzinga uses it for the dashboard "Restart instance" button and `POST /api/management/v1/instances/restart`: a rolling restart, like `kubectl rollout restart`. When `storage.serviceAccount` is set, that ServiceAccount gets the Role instead and no new one is created.

Upgrading moves api and backoffice from the namespace's `default` ServiceAccount to the new one. If the Mzinga images are pulled with secrets attached to `default`, list them in `restart.serviceAccount.imagePullSecrets` (otherwise the new pods can't pull, and the rollout stops with the old pods still running). Set `restart.enabled: false` to keep the old behaviour: the button restarts only the pod that served the request.

## Event delivery

Settings for webhooks, event subscriptions and the outbox go in `events`. They need mzinga-apps with event subscriptions; older versions ignore them. Non-secret settings (`HOOKS_*` and `OUTBOX_*` keys only) go in `events.config`; secrets go in a Secret named by `events.secretRef`, loaded by api and backoffice. The settings are described in the "Event subscriptions" and "Guaranteed delivery (outbox)" sections of the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#event-subscriptions).

```yaml
events:
  config:
    HOOKS_REQUIRE_HTTPS: "true"
    HOOKS_ALLOWED_URL_PATTERNS: "https://*.example.com/*"
  secretRef: example-events-secrets
```

The Secret can hold `MZINGA_SECRETS_KEY` (encrypts the signing secrets of event subscriptions and, from apps 2.6, the second step at login; without it a key derived from `MZINGA_SECRET` is used) and `HOOKS_SIGNING_SECRET` (signs v2 HTTP deliveries of `HOOKSURL_*` subscriptions):

```bash
kubectl create secret generic example-events-secrets \
  --from-literal=MZINGA_SECRETS_KEY="$(openssl rand -base64 32)"
```

Set it at the start. With apps 2.6 or later you can also add it later: what was stored before stays readable as long as `secret` is the same. With earlier apps, secrets stored before can't be read then, and signed deliveries fail. Keep it once set: secrets encrypted with it can't be read without it. To change it, use the `<id>:<key>,<id>:<key>` form described in the mzinga-apps README.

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

### Volumes created outside the chart

By default the chart creates the tenant volumes: the claims in `persistence.volumes`, the storage classes in `storageClasses` and, with no cloud storage class, a `local` StorageClass and a hostPath PersistentVolume. When the claims already exist, for example created by Terraform on Azure Files, set:

```yaml
persistence:
  manageVolumes: false
nodePool:
  spot:
    cloud: azure  # only with nodePool.priority: Spot
```

- The chart then creates no PersistentVolume, PersistentVolumeClaim, StorageClass or storage credentials Secret. Workloads mount the existing claim `<tenant>-pvc-<tenant.tier>`; `pvc_sync_hook` mounts `<tenant>-pvc-basic`, `-pro` and `-ultra` (and `-custom` on the custom tier), so create them all.
- The custom tier no longer requires `persistence.volumes.custom`.
- `nodePool.spot.cloud` (`azure`, `aws` or `google`) selects the Spot node label. When empty, the cloud configured in `storageClasses` is used, as before.

### Running without the tenant volume

The workloads mount the tenant volume, which needs ReadWriteMany storage such as Azure Files or EFS. When every file is in cloud storage nothing uses it any more, and you can leave it out:

```yaml
storage:
  provider: s3  # or azure, gcs
persistence:
  enabled: false
```

Each pod then gets an empty folder in its place, which is lost with the pod. The chart refuses the setting while something still keeps files on the volume: `storage.provider: local`, `STORAGE_COLLECTIONS` in `storage.config` (the other collections stay on the volume), `kestra.enabled`, `pvc_sync_hook.enabled` or `sampleFrontend.enabled`.

The chart can't see what is on the volume. On an existing tenant, go in this order:

1. Set `storage.provider`, keep the volume, and migrate the uploaded files: the migration reads them from the volume.
2. Check that no file is missing, and that the logs don't contain `Could not move "<slug>" into the customEntities collection, still read from its file`. Such a definition exists only on the volume, and its collection disappears without it.
3. Set `persistence.enabled: false`. Claims, volumes and files stay, so you can go back by setting it to `true`.
4. Later, with a backup of the volume, remove it. Claims that the chart created go with `persistence.manageVolumes: false`. What happens to the files then depends on the reclaim policy of the volume. Claims created outside the chart are removed where they were created.

### Container user

From Mzinga 2.7 the pods with a Mzinga image run as user and group 1000, not as root, and without extra rights. Mzinga writes uploads to the tenant volume, so user 1000 must be able to write there:

| Volume | What happens |
|---|---|
| Azure Files with the mount options `uid=1000` and `gid=1000`, as in the chart's examples | Nothing to do |
| Volumes that support `fsGroup`, most block storage | Kubernetes gives the files to group 1000 at the first start. With many files this takes a while |
| The hostPath volume that the chart creates without a cloud storage class | An init container gives the files to user 1000 |
| Others, such as NFS or EFS without an access point | Set `containerUser.fixVolumeOwner: true` for the same init container, or change the owner yourself |

- If user 1000 can't write, Mzinga starts and existing files open, but uploads fail. The log has a warning that names the folder.
- The init container runs as root, only to change the owner. Where the cluster forbids that, set `containerUser.fixVolumeOwner: false` and change the owner of the folder once.
- `containerUser.pod` and `containerUser.container` are the two `securityContext`. Keep the user at 1000: the images don't start with another one, except root.

To go back to root, for example until the volume is ready:

```yaml
containerUser:
  runAsRoot: true
```

### Upgrading to Mzinga apps 2.7

- **The pods no longer run as root.** With uploads on a volume, look at the table in [Container user](#container-user) first.
- **Images older than 2.7.0 need root.** With such a tag in `image.tag`, the chart stops with a message: remove the tag, or set `containerUser.runAsRoot: true`.
- **The images have no `npm`, `bash` or `curl` any more.** Use `sh`, `wget` and `node` in scripts that run something inside the pods.
- **Removed and hidden fields of custom entities are no longer in the answers of the API.** Before the upgrade, list them with the 2.7 image and the settings of the instance (`MZINGA_CONFIG_PATH=dist/mzinga.config.js node dist/scripts/listRemovedFields.js`), and check that no site or integration reads one of them. `customEntities.returnRemovedFields: true` keeps the old answers.

### Upgrading to chart 2.0

Mzinga 2.0 releases core, apps and this chart together as 2.0.0. Chart 1.0.0 is chart 0.13.6 and apps 1.0.0 is apps 0.31.1, renumbered without changes so that the three share the major version: upgrading from 0.x to 1.0.0 changes nothing, and these steps apply from 1.x and from any 0.x release alike. The apps images `1.0.0-alpha.N` and `1.0.0-beta.N` were early 2.0 prereleases: use `2.0.0` instead.

**Support:** chart 2.x is the current line; charts 1.x and 0.x no longer receive updates, security fixes included. See [Versions and support](https://docs.mzinga.io/upgrading/versions-and-support).

Chart 2.0 runs Mzinga apps 2.0, which keeps custom entity definitions in the database. Definitions are created and changed through the admin UI or the API; plain collections apply without a restart, and auth or upload collections show a restart prompt (or take `restart=true` on the API).

- The custom entity file pipeline is removed: the `ce-enabler` CronJob, the `copy_files_hook` Jobs, their scripts, and the `<tenant>-sa` ServiceAccount with its Role on Deployments. Helm deletes them on upgrade. A release that still sets `copy_files_hook.enabled: true` fails with a message; delete the key. `cron_jobs.extensibility` is ignored and can be deleted.
- The tenant volume stays: it holds uploaded files with `storage.provider: local` (the default), and on the first start apps 2.0 imports the definition files it finds there into the database, once.
- The `time-based-executions` CronJob, its script and Secret are removed, with `cron_jobs` and `api.api_key`: scheduled tasks are fired by Mzinga itself (see [Scheduled tasks](#scheduled-tasks)). `scheduler.debug` is ignored.
- The rolling restart uses its own ServiceAccount and a Role limited to the api and backoffice Deployments (see [Rolling restart](#rolling-restart)).
- Apps 2.0 runs its upgrade migrations (roles, admin webhooks, user API keys, admin operations) once, in a pre-upgrade Job and again at the pods' start (see [Startup migrations](#startup-migrations)).
- The role variables (`PAYLOAD_PUBLIC_*_ROLES`) are no longer read: apps 2.0 copies them into Admin > Roles at its first start, and `PAYLOAD_PUBLIC_API_KEY_SELF_SERVICE_ROLES` has no default any more (see [Roles](#roles)). Remove them after the upgrade.
- User API keys are off: integrations send `Authorization: api-clients API-Key <same key>` (see [API clients](#api-clients)).
- Chart 2.0 needs mzinga-apps 2.0. The variables the chart sets use the `MZINGA_` names: `MZINGA_PUBLIC_SERVER_URL`, `MZINGA_PUBLIC_COOKIE_DOMAIN`, `MZINGA_PUBLIC_OIDC_COOKIE_NAME` and `MZINGA_SECRET` in the credentials Secret. In `customization` and existing Secrets, the `PAYLOAD_` names keep working until Mzinga 3.0; when both are set, the `MZINGA_` one wins (`helm upgrade` warns when they differ).
- SSO variables have OIDC names (see [Single sign-on](#single-sign-on-zitadel-keycloak-or-another-oidc-provider)); `helm upgrade` lists the Zitadel names still in use.
- Each deployment serves only its part (`MZINGA_MODE`, see [Real-time](#real-time)): the api host serves REST and GraphQL only; the admin UI, `/api/admin` and the management API (`/api/management/v1`) are on the backoffice host. Point management clients (Terraform provider, operator, scripts) at the backoffice URL.
- `ws` runs the api image in real-time mode instead of the separate WebSocket service. Clients get the documents the API would return to them, with their credential; anonymous clients get what anonymous API requests see. `ws.image` now defaults to `api.image`, `ws.publicURL` is no longer used, and `database.additionalOptions.api` and `.ws` default to `readPreference=secondaryPreferred&readConcernLevel=majority` (was `readPreference=secondary`). Clients that never subscribe keep receiving `alerts` (`ws.defaultCollections`). [Moving from the WSS service](https://docs.mzinga.io/run/realtime#moving-from-the-wss-service) shows one message in both formats.
- `api.customization` and `backoffice.customization` are empty by default. The chart adds its defaults (`MZINGA_PUBLIC_DISABLED_ENTITIES_SLUGS`, and `MZINGA_PUBLIC_DISABLE_LOCAL_STRATEGY: "0"` on the backoffice) only when the release sets neither the `MZINGA_` nor the `PAYLOAD_` name, so a release keeps its values under either name (see [Variable names](#variable-names)).
- `backoffice.customization` no longer sets placeholder images for the logo and icon: the admin UI shows the Mzinga logo and mark. Releases that set `PAYLOAD_PUBLIC_CUSTOM_LOGO_SRC` or `PAYLOAD_PUBLIC_CUSTOM_ICON_SRC` in their own values keep their images; a release that copied the placeholder URLs can delete them.
- The sync service (`sync.enabled`) needs `sync.mzinga.apiKey`, or `sync.existingSecret`: the chart no longer ships a placeholder. Use an API client key.

### Upgrading to Mzinga apps 2.6

The values stay the same, and there is no data migration. Three things are worth a look:

- **`MZINGA_SECRETS_KEY`** (see [Event delivery](#event-delivery)) also encrypts the second step at login. Set it best before the first person uses an authenticator app; without it, the apps stop working when `secret` changes. If event subscriptions already sign their deliveries without it, add it only after the upgrade to apps 2.6.
- **New passwords have to keep [rules](#password-rules):** 12 characters, with an uppercase letter, a lowercase letter and a number, and not one of the last 12 passwords of the account. Passwords from before go on working. Check scripts that create users.
- **What works differently** for scripts and pipelines: [Upgrading to Mzinga 2.6](https://docs.mzinga.io/upgrading/upgrading-to-2.6).

### Upgrading from earlier chart versions

- With client-side apply, which is the Helm 3 default, the first upgrade removes `spec.replicas` from the HPA-managed Deployments (pro and ultra tiers). Kubernetes then sets them to 1 replica until the HPA scales them back up ([Kubernetes docs](https://kubernetes.io/docs/concepts/workloads/autoscaling/horizontal-pod-autoscale/#migrating-deployments-and-statefulsets-to-horizontal-autoscaling)). Upgrade at a quiet time.
- All pods restart once, because of the new topology spread constraints and annotations.
- On the basic tier, `<workload>.replicas` is now applied; earlier versions always ran 1 replica.
- Pods no longer restart on upgrades that change nothing. Images with mutable tags (an empty `tag` means `latest`) aren't pulled again unless you set `rolloutOnEveryUpgrade: true` or pin the tags.

## Startup migrations

Mzinga apps 2.0 migrates 0.x data at its start (see "Upgrading from 0.x" in the mzinga-apps README). Each migration runs once, under a claim in the `apps-migrations` collection: when several pods start together, one runs it and the others wait, and a pod is ready only once its start is complete (`/probes/ready`).

With `migrations.job.enabled` (the default), a pre-upgrade hook Job runs the migrations with the api image before the new pods roll out, while the previous pods keep serving. Argo CD runs it as a PreSync hook, at every sync. When the migrations are already done it ends in a few seconds.

`helm upgrade` waits for the Job up to `--timeout` (5 minutes by default). The first upgrade from 0.x copies the admin operations into the audit log, which takes longer on a large database: pass a longer timeout, for example `--timeout 30m` (the Job itself stops after `migrations.job.activeDeadlineSeconds`).

- The Job runs before the release's objects are updated, so it uses the database Secret, the credentials Secret and the ConfigMaps of the previous release. Missing ones are skipped; without database settings (a first install) it exits without migrating.
- It uses the database's primary (`database.additionalOptions.backoffice`) and never fires scheduled tasks.
- A failed migration fails the Job and the upgrade, before any pod changes: read the Job's logs (`kubectl logs job/<api.name>-migrations`), fix the cause and upgrade again. The failed Job stays until the next upgrade. To upgrade anyway, set `migrations.job.enabled: false`: the pods retry the migration at their start.
- It runs with the namespace's `default` ServiceAccount unless `migrations.job.serviceAccountName` is set; add `migrations.job.imagePullSecrets` when that ServiceAccount can't pull the api image.
- An api image without the migration script (2.0.0 prereleases before it) skips the Job.

## Audit log to a SIEM

Mzinga keeps its audit log in the database: changes to every collection, logins and administrative operations. With `auditLog.stdout: true` it also writes each entry to standard output, off by default:

```yaml
auditLog:
  stdout: true
```

- **One JSON object per line,** next to the other logs of the api, backoffice, scheduler, relay and real-time pods. Route the lines with `"type": "mzinga.audit"` in your log aggregator to the SIEM.
- **Turning it on or off restarts these pods.**
- **The database stays the complete record.** Lines are written after a change is saved; one can be missing if a pod is killed at that moment.
- **Lines hold names or email addresses of users.** Consider it for access to the aggregator and its retention.

### Reads

`auditLog.reads: true` also records which records logged-in users and API clients read, in the database and, with `stdout`, on standard output. It is off by default, because one page of the backoffice reads several collections: expect many more entries, and plan database and aggregator space for them. Anonymous visitors of a website aren't recorded.

`auditLog.retentionDays` says how long an entry stays in the database: 365 days without it, `0` for ever. A new value counts for new entries. Your log aggregator has a retention of its own.

The fields are described in the [Mzinga apps README](https://github.com/mzinga-io/mzinga-apps#sending-it-to-a-siem).

## Password rules

What a new password of a Mzinga user needs. Without settings: 12 characters, with an uppercase letter, a lowercase letter and a number, and not one of the last 12 passwords of the account. Needs apps 2.6 or later.

```yaml
passwordRules:
  minLength: 14
  require: [uppercase, lowercase, number, symbol]
  history: 20
```

- `minLength` goes from 8 to 64. `require: []` asks for the length only. `history` goes from 0, which allows every password again, to 24.
- **Passwords don't expire,** because regular changes lead to weaker ones. When a policy asks for it, set `maxAgeDays`, for example `90`: the login then asks for a new password after so many days, and nobody is locked out. Scripts that log in with a password stop at that day: use an API client for them.
- **Passwords from before go on working.** The rules count when somebody sets a new one: in the backoffice, with the API or with the link of an email.
- **On a new installation** `tenant.password`, for the first user, has to keep them too. Otherwise Mzinga refuses it and the first user is missing.
- They don't count for logins with an external provider.

## Privileged identity management

Extra protection for what administrators can do, off by default:

```yaml
privilegedIdentityManagement:
  enabled: true
```

- **The role `admin` needs a second step at login.** Who has none sets it up at the next login.
- **Each administration change asks for a new code,** for example for a user, a role or an access rule.
- **Every administrator gets an email** about each change.

Before you turn it on:

- **Mzinga needs a mail service** (`sendgridApiKey`): it sends the emails, and the codes for people who log in with an external provider.
- **API keys and AI assistants can't administer any more,** also with the role `admin`. An automation that changes users, roles or custom entities stops working; content isn't affected.

The details are in "Privileged identity management" in the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#privileged-identity-management).

## AI assistants (MCP)

With `mcp.enabled: true` the backoffice serves `/api/mcp`, off by default. AI assistants that know the [Model Context Protocol](https://modelcontextprotocol.io) can then work in Mzinga with a person's own account, or an automation with an API client:

```yaml
mcp:
  enabled: true
```

- **Assistants reach the backoffice's own address.** Let the Ingress or gateway pass `/api/mcp`, `/.well-known/oauth-protected-resource` and `/.well-known/oauth-authorization-server` to the backoffice, as it does with every other path.
- **Mzinga reads the description of an assistant from the internet** (https) when a person connects it. If egress is restricted, allow it for the backoffice; API clients don't need it.
- **Who may do what** is decided in Mzinga: see "MCP server for AI assistants" in the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#mcp-server-for-ai-assistants).

## Scheduled tasks

Mzinga fires each scheduled task (Admin → Scheduled Tasks) on its own cron schedule, from a loop inside the server; see "Scheduled tasks" in the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#scheduled-tasks). `scheduler.mode` selects where the loop runs:

- `app` (default): in the api and backoffice pods. Every pod checks for due tasks, and each slot still fires once.
- `dedicated`: in a separate Deployment (`scheduler.name`, the api image, no Service), with the loop turned off in api and backoffice. Use it to keep the work away from request-serving pods.
- `off`: nowhere; no scheduled task fires.

`scheduler.intervalMs` sets how often the loop looks for due tasks (default 60 seconds).

## Outbox relay

The relay is the loop that delivers events from the outbox to webhooks and RabbitMQ; see "Guaranteed delivery (outbox)" in the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#guaranteed-delivery-outbox). `relay.mode` selects where it runs:

- `app` (default): in the api and backoffice pods, and in the scheduler pods when `scheduler.mode` is `dedicated`. Each event is taken by one pod.
- `dedicated`: in a separate Deployment (`relay.name`, the api image, no Service), with the relay turned off everywhere else. Use it when many deliveries or slow destinations take resources from the pods that serve requests.

With `dedicated`, events wait in the outbox while no relay pod runs, and are delivered when it's back. Don't set `OUTBOX_RELAY_ENABLED` in `events.config`: the chart sets it.

## Monitoring

Every Mzinga pod serves Prometheus metrics on port 8888 (`/metrics`), reachable only inside the cluster. With mzinga-apps 2.1 or later they include the state of the outbox: see "Metrics" in the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#metrics).

With the [Prometheus Operator](https://prometheus-operator.dev/), the chart can create the scrape configuration and the alerts. Both are off by default:

```yaml
monitoring:
  labels:
    release: kube-prometheus-stack # what your Prometheus selects
  podMonitor:
    enabled: true
  alerts:
    enabled: true
```

| Alert | Raised when | What to do |
|---|---|---|
| `MzingaEventsDead` | In the last hour, events reached the maximum attempts and are no longer retried | Fix the destination, then replay them with the management API |
| `MzingaEventsDelayed` | The oldest waiting event is older than `monitoring.alerts.oldestPendingSeconds` (30 minutes) for 5 minutes | Check that a relay is running |

`MzingaEventsDead` resolves an hour after the last failure, also when the events weren't replayed. The alerts select metrics by the `namespace` label, which the PodMonitor adds; without the PodMonitor, make sure that your scrape configuration does.

## Real-time

`ws.enabled: true` deploys the real-time service: the api image with `MZINGA_MODE=realtime`, on the `ws` hostname. It serves only WebSockets ([Socket.IO](https://socket.io/docs/v4/)), probes and metrics; see "Deployment modes" in the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#deployment-modes) for the client protocol.

| Deployment | `MZINGA_MODE` | Serves |
|---|---|---|
| backoffice | `backoffice` | admin UI, REST, GraphQL, management API |
| api | `api` | REST, GraphQL |
| ws | `realtime` | WebSockets |

- Every change is read back with the client's own credential (token, API key, or the session cookie from one of `ws.allowedOrigins`), so clients get what the API returns to them. Anonymous clients get what anonymous API requests see.
- `ws.collections` limits what clients may subscribe to (default: any collection the client can read). `ws.defaultCollections` (default `alerts`) subscribes every socket when it connects, for clients that never send `subscribe`.
- The pods use the api settings (`api.customization`, storage, credentials) plus `ws.customization`.
- api and ws read from the secondaries with majority read concern (`database.additionalOptions`); the backoffice reads from the primary. ws waits `ws.readDelayMs` (2 s) after each change before reading it, so the secondaries have applied it. Before reading, ws checks that the secondary has the change, and waits the delay again at most twice. If your secondaries often lag more than that, raise the delay. api and ws are frontend services and stay eventually consistent: keep them on the secondaries, and send frontend writes to the api as the signed-in user (they always go to the primary).
- `ws.connectionLimits` caps open connections (`perClient`, default 100) and requests per second (`requestsPerSecond`, default 20) per client IP address on the Ingress (ingress-nginx). Clients behind one NAT or proxy share an address. With `exposure.type: gateway`, set limits on the Gateway instead.
- When `restart.enabled`, the rolling restart that follows a new auth or upload collection restarts ws too, so its pods know the new collection.
- With more than one replica, Socket.IO's HTTP long-polling needs sticky sessions: the default Ingress annotations set ingress-nginx cookie affinity. With `exposure.type: gateway`, configure session affinity on the Gateway, or have clients use the WebSocket transport only.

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

Metrics stay inside the cluster by default. `exposure.publicMetrics: true` routes `/metrics` (port 8888) through the Ingress or HTTPRoute; protect it there. mzinga-apps before 2.1 doesn't use port 8888: use this chart version with the images it ships.

From mzinga-apps 2.2 the backoffice serves the API documentation (Swagger UI) on `/api-docs`. It answers only logged-in admins and editors, on every exposure type, so it needs no setting here.

## Variable names

Mzinga variables use the `MZINGA_` prefix: `MZINGA_PUBLIC_*` for settings the admin UI also reads, `MZINGA_*` for the others. The 0.x names (`PAYLOAD_PUBLIC_*`, `PAYLOAD_*`) keep working until Mzinga 3.0; when both names of a variable are set, Mzinga uses the `MZINGA_` one, and `helm upgrade` lists the pairs whose values differ.

`api.customization` and `backoffice.customization` are empty by default. When the release sets neither name of a variable, the chart adds its default under the `MZINGA_` name:

| Variable | Workloads | Default |
|---|---|---|
| `MZINGA_PUBLIC_DISABLED_ENTITIES_SLUGS` | api, backoffice | `organizations,projects,environments,assets` |
| `MZINGA_PUBLIC_DISABLE_LOCAL_STRATEGY` | backoffice | `"0"` |

A value set under either name replaces the default; an empty string is kept as it is. Set the key to `null` to leave the variable out.

## Access control

api and backoffice run the same Mzinga server, so set access and SSO variables in **both** `api.customization` and `backoffice.customization`, with the same values. Variables starting with `MZINGA_PUBLIC_` (or the old `PAYLOAD_PUBLIC_`) are also sent to the browser (`env-config.js`): never put secrets in them. Details are in the "Roles and Access" section of the [mzinga-apps README](https://github.com/mzinga-io/mzinga-apps#roles-and-access).

### Roles

| Role | Can do | Admin panel |
|---|---|---|
| `admin` | Everything, including administration (users, custom entity definitions, webhooks, DB indexes, admin operations, scheduled tasks, communications). | Yes |
| `editor` | Create, read, update and delete content, alerts, forms and form submissions. No administration. | Yes |
| `mzinga-owner` | On the control-plane instance, manage the organizations, projects, environments and assets it owns. | Yes (Owners only) |
| `pipelines-admin` | Manage every pipeline and the credentials that pipelines use. No other administration. | Yes |
| `public` | Frontend users, and the default role of new users (including SSO users). Read through the API; write nothing. | No |

Custom roles and their capabilities (open the backoffice, write content, read the audit log) are managed in Admin > Roles. Only admins can change a user's roles.

The 0.x variables `PAYLOAD_PUBLIC_ADMIN_PANEL_ROLES`, `PAYLOAD_PUBLIC_CONTENT_WRITE_ROLES`, `PAYLOAD_PUBLIC_ADDITIONAL_ROLES` and `PAYLOAD_PUBLIC_API_KEY_SELF_SERVICE_ROLES` are no longer read by mzinga-apps 2.0. At its first start, apps 2.0 copies their values into Admin > Roles. Keep them in `api.customization` and `backoffice.customization` for that first upgrade (either pod may run the copy), then remove them; `helm upgrade` prints a reminder while they're set.

### API clients

Applications authenticate as API clients (Admin > API clients) and send `Authorization: api-clients API-Key <key>`. Each client has its own roles and a key shown once.

User API keys are off in mzinga-apps 2.0. At the first start, every user with an enabled key gets an API client with the same roles and the same key, so integrations only change the header (`users` becomes `api-clients`). To turn user keys back on for one more major version, set `MZINGA_PUBLIC_USER_API_KEYS_ENABLED: "true"` in both `api.customization` and `backoffice.customization`.

## Single sign-on (Zitadel, Keycloak or another OIDC provider)

SSO is off by default. The login is standard OIDC (authorization code with PKCE), through `@mzinga/plugin-oidc`; see its README for every setting.

In the provider, create a public application (PKCE, no client secret) with the authorization code grant and a redirect URI on the backoffice hostname, for example `https://<backoffice hostname>/oauth/oidc/callback`. Any path works, as long as it matches `MZINGA_PUBLIC_OIDC_REDIRECT_URI`.

| Key | Description |
|---|---|
| `MZINGA_PUBLIC_ENABLE_OIDC_PLUGIN` | `"true"` to enable SSO. |
| `OIDC_PROVIDER` | Preset: `generic` (default), `zitadel` or `keycloak`. It sets the default scope and where roles come from. |
| `MZINGA_PUBLIC_OIDC_ISSUER` | Issuer URL. The endpoints are discovered from `<issuer>/.well-known/openid-configuration` unless set below. |
| `MZINGA_PUBLIC_OIDC_CLIENT_ID` | Client ID of the provider application. |
| `MZINGA_PUBLIC_OIDC_REDIRECT_URI` | The redirect URI registered in the provider. |
| `MZINGA_PUBLIC_OIDC_AUTHORIZE_ENDPOINT`, `MZINGA_PUBLIC_OIDC_TOKEN_ENDPOINT`, `MZINGA_PUBLIC_OIDC_USER_INFO` | Optional: explicit endpoints instead of discovery. |
| `MZINGA_PUBLIC_OIDC_SCOPE` | Optional. Default `openid email profile`, plus `urn:zitadel:iam:user:metadata` with the Zitadel preset. |
| `MZINGA_PUBLIC_OIDC_ORGANIZATION_ID` | Zitadel only: adds the organization scope to the login. |
| `MZINGA_PUBLIC_DISABLE_LOCAL_STRATEGY` | `"1"` to turn off email and password login, leaving SSO only. Default `"0"`, added by the chart when neither name is set; the old name `PAYLOAD_PUBLIC_DISABLE_LOCAL_STRATEGY` works too, `MZINGA_` wins. |

The chart sets the SSO cookie name (`MZINGA_PUBLIC_OIDC_COOKIE_NAME`, `<tenant>_idp_token`) and the cookie domain.

**Old names.** The 0.x names `PAYLOAD_PUBLIC_ENABLE_ZITADEL_PLUGIN` and `PAYLOAD_PUBLIC_ZITADEL_*` still work until Mzinga 3.0, with a warning in the logs, and `helm upgrade` lists them. Deployments that use them get the `zitadel` preset; when you rename them to the OIDC names, set `OIDC_PROVIDER: zitadel` to keep it.

**Users.** On the first login the user is created with the `public` role, unless the provider supplies roles. An existing user with the same email is linked only if the provider reports the email as verified.

**Applications with a token of the provider.** An application can call the API with `Authorization: Bearer <access token>`. Set `OIDC_AUDIENCE` to the audience that these tokens carry, in `api.customization` and `backoffice.customization`: without it they are refused. In Zitadel it is the project ID; in Keycloak, add an audience mapper to the client. For a service account, also fill in **OIDC service account** on an API client in the backoffice. More in [the plugin's documentation](https://docs.mzinga.io/plugins/oidc#bearer-tokens).

**Profile fields.** First and last name come from the provider. `OIDC_FIELDS_MAPPINGS` (apps 2.6.1 or later) copies other claims, as a JSON array: `[{"from":"given_name","to":"firstName"},{"from":"family_name","to":"lastName"}]`. It replaces the default.

**Roles from the provider** (server-side variables):

| Key | Description | Default |
|---|---|---|
| `OIDC_ROLES_SOURCE` | `zitadel-metadata`: the Zitadel user metadata key `roles` (`admin,editor` or `["admin","editor"]`). `claim`: the userinfo claim named by `OIDC_ROLES_CLAIM`. | `zitadel-metadata` with the Zitadel preset, otherwise `claim` |
| `OIDC_ROLES_CLAIM` | Claim path for the `claim` source: `urn:zitadel:iam:org:project:roles` for Zitadel project roles (enable "Assert Roles on Authentication" on the project), `realm_access.roles` for Keycloak realm roles (the Keycloak preset's default), `groups`, ... | none |
| `OIDC_ROLES_MAPPING` | JSON object mapping provider roles to Mzinga roles, e.g. `{"cms-editors":"editor","cms-admins":"admin"}`. Unmapped roles pass through; unknown roles are dropped. | none |
| `OIDC_MISSING_ROLES_POLICY` | When the provider supplies no known role: `keep` leaves the user's roles unchanged, `default` resets them to `public` (use it when roles are managed only in the provider). | `keep` |

With the generic preset and no `OIDC_ROLES_*` settings, no roles are read and users keep the roles they have. With an SSO session, the user's profile and roles are read from the provider on every request, so changes in the provider apply right away.

```yaml
api:
  customization: &sso
    MZINGA_PUBLIC_ENABLE_OIDC_PLUGIN: "true"
    OIDC_PROVIDER: zitadel
    MZINGA_PUBLIC_OIDC_ISSUER: https://zitadel.example.com
    MZINGA_PUBLIC_OIDC_CLIENT_ID: "[CLIENT_ID]"
    MZINGA_PUBLIC_OIDC_ORGANIZATION_ID: "[ORG_ID]"
    MZINGA_PUBLIC_OIDC_REDIRECT_URI: https://admin.example.com/oauth/oidc/callback
    OIDC_ROLES_SOURCE: claim
    OIDC_ROLES_CLAIM: "urn:zitadel:iam:org:project:roles"
    OIDC_ROLES_MAPPING: '{"cms-editors":"editor","cms-admins":"admin"}'
backoffice:
  customization: *sso   # same values on both
```

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| api.affinity | object | `{}` | Affinities for MZinga api service |
| api.autoscaling | object | `{"enabled":null,"maxReplicas":null,"minReplicas":null}` | HPA settings. Empty values use the tenant tier defaults: pro 3-5 replicas, ultra `replicas`-7, basic no HPA. Set `enabled: true` and `maxReplicas` to autoscale on the basic tier. |
| api.customization | object | `{}` | Environment of the api (ConfigMap), also used by `ws` and the dedicated scheduler. Use the `MZINGA_` names (the `PAYLOAD_` names work until Mzinga 3.0). The chart adds `MZINGA_PUBLIC_DISABLED_ENTITIES_SLUGS: organizations,projects,environments,assets` when neither name is set here; set it to `null` to leave it out. |
| api.hostname | string | `""` | Public hostname. Empty: `api-<tenant>.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| api.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| api.image | object | `{"registry":"ghcr.io","repository":"mzinga-io/mzinga-api","tag":""}` | Image of the API. The official images are on the GitHub container registry; the same tags are on the legacy registry `newesissrl.azurecr.io` (repository `mzinga/payload/gh/api`) until it is retired. |
| api.image.tag | string | `""` | Image tag. Empty: the chart `appVersion` (the mzinga-apps release this chart version ships). |
| api.ingress.annotations."cert-manager.io/cluster-issuer" | string | `"letsencrypt-production"` |  |
| api.ingress.annotations."kubernetes.io/ingress.allow-http" | string | `"false"` |  |
| api.ingress.annotations."kubernetes.io/tls-acme" | string | `"true"` |  |
| api.ingress.annotations."nginx.ingress.kubernetes.io/proxy-body-size" | string | `"100m"` |  |
| api.ingress.class | string | `"nginx"` | Name of the ingress class that will be used when creating api ingress resource. |
| api.name | string | `"mzinga-api"` |  |
| api.otel_console_exporter | string | `"1"` |  |
| api.otel_log_level | string | `""` |  |
| api.publicURL | string | `""` |  |
| api.replicas | int | `1` |  |
| api.resources.limits.cpu | int | `1` |  |
| api.resources.limits.memory | string | `"500Mi"` |  |
| api.resources.requests.cpu | float | `0.5` |  |
| api.resources.requests.memory | string | `"250Mi"` |  |
| api.tolerations | list | `[]` |  |
| api.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| auditLog | object | `{"reads":false,"retentionDays":null,"stdout":false}` | Audit log. See [Audit log to a SIEM](#audit-log-to-a-siem). |
| auditLog.reads | bool | `false` | Also record which records logged-in users and API clients read (`AUDIT_LOG_READS`). Off by default: it adds many entries. Needs Mzinga apps 2.4 or later. |
| auditLog.retentionDays | int | `nil` | Days that an entry stays in Mzinga's database (`AUDIT_LOG_RETENTION_DAYS`). Empty: Mzinga's default, 365. `0` keeps entries forever. A new value counts for new entries. Lines on standard output are kept as long as your log aggregator keeps them. |
| auditLog.stdout | bool | `false` | Also write each audit entry to standard output, as one line of JSON, so that a log aggregator can send it to a SIEM (`AUDIT_LOG_STDOUT`). Off by default. Needs Mzinga apps 2.4 or later. |
| autoscaling | object | `{"behavior":{},"targetCPUUtilizationPercentage":50,"targetMemoryUtilizationPercentage":null}` | Defaults for the HorizontalPodAutoscalers of api, backoffice and ws. |
| autoscaling.behavior | object | `{}` | HPA `behavior` (scale up and down policies). |
| autoscaling.targetCPUUtilizationPercentage | int | `50` | Target average CPU utilization, in percent of the CPU request. |
| autoscaling.targetMemoryUtilizationPercentage | int | `nil` | Target average memory utilization, in percent of the memory request. Empty: not used. |
| backoffice.affinity | object | `{}` | Affinities for MZinga backoffice service |
| backoffice.autoscaling | object | `{"enabled":null,"maxReplicas":null,"minReplicas":null}` | HPA settings. Empty values use the tenant tier defaults: pro 3-5 replicas, ultra `replicas`-7, basic no HPA. Set `enabled: true` and `maxReplicas` to autoscale on the basic tier. |
| backoffice.customization | object | `{}` | Environment of the backoffice (ConfigMap). Use the `MZINGA_` names (the `PAYLOAD_` names work until Mzinga 3.0). The chart adds `MZINGA_PUBLIC_DISABLED_ENTITIES_SLUGS: organizations,projects,environments,assets` and `MZINGA_PUBLIC_DISABLE_LOCAL_STRATEGY: "0"` when neither name of the variable is set here; set a key to `null` to leave the variable out. The admin UI shows the Mzinga logo and mark; `MZINGA_PUBLIC_CUSTOM_LOGO_SRC` and `MZINGA_PUBLIC_CUSTOM_ICON_SRC` replace them with image URLs. |
| backoffice.hostname | string | `""` | Public hostname. Empty: `admin-<tenant>.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| backoffice.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| backoffice.image | object | `{"registry":"ghcr.io","repository":"mzinga-io/mzinga-backoffice","tag":""}` | Image of the backoffice. The official images are on the GitHub container registry; the same tags are on the legacy registry `newesissrl.azurecr.io` (repository `mzinga/payload/gh/backoffice`) until it is retired. |
| backoffice.image.tag | string | `""` | Image tag. Empty: the chart `appVersion` (the mzinga-apps release this chart version ships). |
| backoffice.ingress.annotations."cert-manager.io/cluster-issuer" | string | `"letsencrypt-production"` |  |
| backoffice.ingress.annotations."kubernetes.io/ingress.allow-http" | string | `"false"` |  |
| backoffice.ingress.annotations."kubernetes.io/tls-acme" | string | `"true"` |  |
| backoffice.ingress.annotations."nginx.ingress.kubernetes.io/proxy-body-size" | string | `"100m"` |  |
| backoffice.ingress.class | string | `"nginx"` | Name of the ingress class that will be used when creating backoffice ingress resource. |
| backoffice.name | string | `"mzinga-bo"` |  |
| backoffice.otel_console_exporter | string | `"1"` |  |
| backoffice.otel_log_level | string | `""` |  |
| backoffice.publicURL | string | `""` |  |
| backoffice.replicas | int | `1` |  |
| backoffice.resources.limits.cpu | int | `1` |  |
| backoffice.resources.limits.memory | string | `"500Mi"` |  |
| backoffice.resources.requests.cpu | float | `0.5` |  |
| backoffice.resources.requests.memory | string | `"250Mi"` |  |
| backoffice.tolerations | list | `[]` |  |
| backoffice.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| basedns | string | `"mzinga.io"` |  |
| common.name | string | `"mzinga-common"` | Name of the ConfigMap with the settings shared by api and backoffice. |
| containerPort | int | `3000` |  |
| containerUser | object | `{"container":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}},"fixVolumeOwner":null,"pod":{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}},"runAsRoot":false}` | User and rights of the Mzinga pods (api, backoffice, ws, relay, scheduler and the jobs with the api image). See [Container user](#container-user). |
| containerUser.container | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}` | `securityContext` of the containers. |
| containerUser.fixVolumeOwner | string | `nil` | Give the tenant volume to user 1000 before Mzinga starts, in an init container that runs as root. Empty: only for the hostPath volume that the chart creates without a cloud storage class, where `fsGroup` has no effect. `true`: for other volumes that ignore `fsGroup`, such as NFS. The folder `kestra` keeps its owners. |
| containerUser.pod | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | `securityContext` of the pods. `fsGroup` lets the group 1000 write to volumes that support it. |
| containerUser.runAsRoot | bool | `false` | Run as root, as the chart did before Mzinga 2.7. Needed for images older than 2.7.0. `pod` and `container` below don't count then. |
| credentials | object | `{"env":{},"existingSecret":""}` | Credentials for api and backoffice, loaded with envFrom from a Secret. By default the chart creates `<common.name>-credentials` with `secret` (MZINGA_SECRET), `sendgridApiKey` (SENDGRID_API_KEY) and `credentials.env`. |
| credentials.env | object | `{}` | Extra secret environment variables for api and backoffice, e.g. RABBITMQ_URL or HOOKSURL_* with tokens. Not for PAYLOAD_PUBLIC_* or MZINGA_PUBLIC_* variables, which end up in the admin bundle. |
| credentials.existingSecret | string | `""` | Name of an existing Secret to use instead (for example from External Secrets or Sealed Secrets). It must hold MZINGA_SECRET (or PAYLOAD_SECRET) and SENDGRID_API_KEY; `secret`, `sendgridApiKey` and `credentials.env` are then ignored. Pods don't restart when it changes: restart them after a rotation. |
| customEntities.returnRemovedFields | bool | `false` | Return the values of fields that were removed from a custom entity, or that an extension hides, as up to 2.6 (`CUSTOM_ENTITIES_RETURN_REMOVED_FIELDS`). Off by default: the API leaves them out. Only for a site or integration that still reads one of them. Needs Mzinga apps 2.7 or later. |
| customTier | object | `{"backupFrequency":"daily","maxReplicas":null,"minReplicas":null}` | Settings for `tenant.tier: custom`. Like the other tiers, it uses its own volume, `persistence.volumes.custom` (claim `<tenant>-pvc-custom`). |
| customTier.backupFrequency | string | `"daily"` | Database backup frequency: `daily`, `weekly` or `monthly`. |
| customTier.maxReplicas | int | `nil` | api, backoffice and ws autoscale up to this many replicas when it is higher than `minReplicas`; when they are equal the replica count is fixed (required for the custom tier). |
| customTier.minReplicas | int | `nil` | Replicas of api, backoffice, ws and the sample frontend (required for the custom tier). |
| database.additionalOptions.api | string | `"readPreference=secondaryPreferred&readConcernLevel=majority"` | The frontend API reads from the secondaries, with majority read concern (only data that can't be rolled back). |
| database.additionalOptions.backoffice | string | `"readPreference=primary"` |  |
| database.additionalOptions.ws | string | `"readPreference=secondaryPreferred&readConcernLevel=majority"` | As `api`. The real-time service waits `ws.readDelayMs` after each change before reading it, so the secondaries have applied it. |
| database.backup_enabled | bool | `true` |  |
| database.cron_jobs.azure_storage.account | string | `""` |  |
| database.cron_jobs.azure_storage.container | string | `""` |  |
| database.cron_jobs.azure_storage.credentials_key | string | `""` |  |
| database.cron_jobs.azure_storage.prefix | string | `""` |  |
| database.cron_jobs.backup | string | `"mzinga-db-backup-job"` |  |
| database.cron_jobs.configmap_scripts | string | `"mzinga-db-jobs-scripts"` |  |
| database.cron_jobs.password | string | `""` | Password of the backup database user. Required when `database.backup_enabled` is true. |
| database.cron_jobs.restore | string | `"mzinga-db-restore-job"` |  |
| database.cron_jobs.scheduled_hour | int | `2` |  |
| database.cron_jobs.secret | string | `"mzinga-db-jobs-secret"` |  |
| database.cron_jobs.tolerations | list | `[]` |  |
| database.cron_jobs.username | string | `"backup"` |  |
| database.secretRef | string | `"mzinga-users-creds"` |  |
| database.serviceURI | string | `"mongodb-psmdb-db-newesis.mongodb.svc.cluster.local"` |  |
| database.uriSecret | object | `{"key":"uri","name":""}` | Complete MongoDB connection string in a Secret, instead of `serviceURI` and `secretRef`: for `mongodb+srv://` addresses, other ports or TLS options. It must name the database and have at least one option, e.g. `mongodb+srv://<user>:<password>@<host>/<database>?retryWrites=true`; `additionalOptions` are added to it. |
| env | string | `"production"` |  |
| events | object | `{"config":{},"secretRef":""}` | Event delivery settings for api and backoffice. See "Event subscriptions" and "Guaranteed delivery (outbox)" in the mzinga-apps README. |
| events.config | object | `{}` | Non-secret settings, passed as environment variables to api and backoffice. Only `HOOKS_*` and `OUTBOX_*` keys, e.g. HOOKS_ALLOWED_URL_PATTERNS, HOOKS_REQUIRE_HTTPS, OUTBOX_RELAY_ENABLED, OUTBOX_MAX_ATTEMPTS, OUTBOX_RETENTION_DAYS. Credentials are rejected here: put them in the Secret named by `secretRef`. |
| events.secretRef | string | `""` | Name of an existing Secret loaded with envFrom, e.g. with MZINGA_SECRETS_KEY (encrypts the signing secrets of event subscriptions) and HOOKS_SIGNING_SECRET (signs v2 deliveries of HOOKSURL_* subscriptions). |
| exposure | object | `{"gateway":{"annotations":{},"labels":{},"parentRefs":[]},"publicMetrics":false,"type":"ingress"}` | How api, backoffice, ws, sampleFrontend and sync are exposed outside the cluster. |
| exposure.gateway.annotations | object | `{}` | Annotations for every HTTPRoute. |
| exposure.gateway.labels | object | `{}` | Labels for every HTTPRoute. |
| exposure.gateway.parentRefs | list | `[]` | Gateways the HTTPRoutes attach to, required when `type` is `gateway`. TLS is terminated on the Gateway listener, e.g. `[{name: example-gateway, namespace: gateway-system, sectionName: https}]`. |
| exposure.publicMetrics | bool | `false` | Route `/metrics` (port 8888) through the Ingress or HTTPRoute. By default metrics are reachable only inside the cluster. |
| exposure.type | string | `"ingress"` | `ingress` (networking.k8s.io/v1 Ingress), `gateway` (Gateway API HTTPRoute) or `none`. |
| first_user_hook.debug | bool | `false` |  |
| first_user_hook.name | string | `"mzinga-first-user"` |  |
| first_user_hook.tolerations | list | `[]` |  |
| graphql_disable_displayground_in_production | string | `"1"` |  |
| kestra | object | `{"affinity":{},"drainSeconds":60,"enabled":false,"existingSecret":"","externalDatabase":{"caSecret":{"key":"ca.crt","name":""},"cidrs":["0.0.0.0/0"],"database":"kestra","existingSecret":"","host":"","passwordKey":"password","port":5432,"sslMode":"require","username":"kestra"},"http":{"deniedAddresses":["0.0.0.0/8","10.0.0.0/8","100.64.0.0/10","127.0.0.0/8","169.254.0.0/16","172.16.0.0/12","192.168.0.0/16","::1/128","fc00::/7","fe80::/10"]},"image":{"registry":"ghcr.io","repository":"mzinga-io/mzinga-kestra","tag":"1.0.0"},"imagePullSecrets":[],"javaOpts":"-Xmx768m","name":"kestra","networkPolicy":{"enabled":true,"extraEgress":[],"internet":{"enabled":true,"except":["10.0.0.0/8","172.16.0.0/12","192.168.0.0/16","100.64.0.0/10","169.254.0.0/16"]},"rabbitmq":[]},"postgresql":{"affinity":{},"backup":{"enabled":true,"keep":7,"schedule":"30 3 * * *"},"enabled":true,"image":{"registry":"docker.io","repository":"postgres","tag":"17-alpine"},"name":"kestra-postgresql","persistence":{"size":"8Gi","storageClassName":""},"resources":{"limits":{"memory":"512Mi"},"requests":{"cpu":"50m","memory":"256Mi"}},"tolerations":[]},"resources":{"limits":{"memory":"1536Mi"},"requests":{"cpu":"100m","memory":"900Mi"}},"retentionDays":30,"temporaryStorage":"10Gi","terminationGracePeriodSeconds":90,"tolerations":[],"username":"mzinga@example.com","workerThreads":32}` | [Kestra](https://kestra.io), the engine for Mzinga pipelines. Off by default. See [Kestra](#kestra). |
| kestra.drainSeconds | int | `60` | Seconds Kestra waits for running tasks when it stops. |
| kestra.enabled | bool | `false` | Install Kestra, and its PostgreSQL unless `kestra.postgresql.enabled` is false. |
| kestra.existingSecret | string | `""` | Secret with `username` (an email address), `password` (at least one capital letter and one digit), `mzinga-api-key` (16 characters or more), `encryption-key` (32 bytes in base64) and, for the PostgreSQL installed here, `postgres-password`. Empty: `<name>-internal`, created when missing. |
| kestra.externalDatabase | object | `{"caSecret":{"key":"ca.crt","name":""},"cidrs":["0.0.0.0/0"],"database":"kestra","existingSecret":"","host":"","passwordKey":"password","port":5432,"sslMode":"require","username":"kestra"}` | An existing PostgreSQL 14 or later, e.g. Amazon Aurora or Google Cloud SQL; used when `postgresql.enabled` is false. The database must exist and the user must own it; no superuser rights needed. Backups are yours. |
| kestra.externalDatabase.caSecret.name | string | `""` | Secret with the CA certificate (PEM), e.g. the Amazon RDS bundle or the Cloud SQL server CA. |
| kestra.externalDatabase.cidrs | list | `["0.0.0.0/0"]` | Address ranges the NetworkPolicy opens on `port`. Narrow it to the database's subnets. |
| kestra.externalDatabase.existingSecret | string | `""` | Secret with the user's password. Required. |
| kestra.externalDatabase.sslMode | string | `"require"` | disable, require, verify-ca or verify-full. The verify modes need `caSecret`. |
| kestra.http.deniedAddresses | list | `["0.0.0.0/8","10.0.0.0/8","100.64.0.0/10","127.0.0.0/8","169.254.0.0/16","172.16.0.0/12","192.168.0.0/16","::1/128","fc00::/7","fe80::/10"]` | Addresses that the HTTP requests of pipelines can't reach, so that pipeline authors can't use Kestra to call services inside the cluster. Names that resolve to them are refused too. There is no list of exceptions: to allow an internal address, replace its range with narrower ones. |
| kestra.image.repository | string | `"mzinga-io/mzinga-kestra"` | Kestra 2.0 (long-term support) with the plugins Mzinga uses. |
| kestra.networkPolicy.enabled | bool | `true` | Limit what Kestra and its PostgreSQL can reach and who reaches them. Recommended, not required: it has an effect when the cluster enforces NetworkPolicies, and none otherwise. |
| kestra.networkPolicy.extraEgress | list | `[]` | More rules for Kestra's outgoing connections, for example to Kafka or an internal service. |
| kestra.networkPolicy.internet.enabled | bool | `true` | Let pipelines reach addresses outside the cluster. |
| kestra.networkPolicy.rabbitmq | list | `[]` | Where your RabbitMQ runs, as NetworkPolicy peers. Not needed for the RabbitMQ installed by this chart. |
| kestra.postgresql.backup.keep | int | `7` | Dumps kept on the tenant volume, in `kestra/backups`. |
| kestra.postgresql.enabled | bool | `true` | PostgreSQL for Kestra, installed only when `kestra.enabled` is true. Set to false to use your own: see `kestra.externalDatabase`. |
| kestra.postgresql.persistence.storageClassName | string | `""` | Empty: the cluster's default StorageClass. |
| kestra.retentionDays | int | `30` | Days that finished runs are kept. |
| kestra.temporaryStorage | string | `"10Gi"` | Largest size of Kestra's temporary files, for example the files that pipelines work with. Above it, Kubernetes restarts Kestra instead of letting it fill the disk of the node. |
| kestra.terminationGracePeriodSeconds | int | `90` | Must be greater than `drainSeconds`. |
| kestra.username | string | `"mzinga@example.com"` | User name of Kestra's basic authentication (an email address). The password is generated. |
| kestra.workerThreads | int | `32` | Tasks that Kestra works on at the same time. Each active pipeline that listens to a RabbitMQ queue or a Kafka topic keeps one thread busy (two for a moment when it changes), so Mzinga accepts (`workerThreads` - 8) / 2 of them: 12 by default. |
| mcp | object | `{"allowedOrigins":[],"enabled":false}` | AI assistants that work in Mzinga through the Model Context Protocol. See [AI assistants](#ai-assistants-mcp). |
| mcp.allowedOrigins | list | `[]` | Web pages, other than the backoffice itself, whose scripts may call it (`MCP_ALLOWED_ORIGINS`), for example `https://assistant.example.com`. |
| mcp.enabled | bool | `false` | Serve `/api/mcp` on the backoffice (`MCP_BACKOFFICE_ENABLED`). Off by default. Needs Mzinga apps 2.6 or later. |
| migrations | object | `{"job":{"activeDeadlineSeconds":1800,"backoffLimit":1,"enabled":true,"imagePullSecrets":[],"resources":{},"serviceAccountName":"","tolerations":[]}}` | Startup migrations before an upgrade. See [Startup migrations](#startup-migrations). |
| migrations.job.activeDeadlineSeconds | int | `1800` | Seconds before the Job is stopped and the upgrade fails. |
| migrations.job.backoffLimit | int | `1` | Retries of a failed run. |
| migrations.job.enabled | bool | `true` | Run the startup migrations in a pre-upgrade hook Job (Argo CD: PreSync) with the api image, before the new pods roll out. The pods run the same migrations at start, so turning it off is safe. |
| migrations.job.imagePullSecrets | list | `[]` | Image pull secrets of the Job, e.g. `[{name: acr-pull}]`, when the `default` ServiceAccount doesn't have them. |
| migrations.job.serviceAccountName | string | `""` | ServiceAccount of the Job. Empty: the namespace's `default` ServiceAccount (the chart's own ServiceAccounts don't exist yet when Argo CD runs the hook for a first install). |
| migrations.job.tolerations | list | `[]` | Tolerations added to `api.tolerations`. |
| mongodb | object | `{"affinity":{},"backup":{"enabled":true,"keep":7,"schedule":"0 2 * * *","size":"8Gi","storageClassName":""},"enabled":false,"existingAppSecret":"","existingSecret":"","image":{"registry":"docker.io","repository":"mongo","tag":""},"imagePullSecrets":[],"name":"mongodb","networkPolicy":{"enabled":true,"extraFrom":[]},"nodeSelector":{},"persistence":{"size":"8Gi","storageClassName":""},"replicas":3,"resources":{"limits":{"memory":"1Gi"},"requests":{"cpu":"50m","memory":"400Mi"}},"tolerations":[]}` | MongoDB replica set installed with the chart, for minimal setups, tests and small volumes. For anything else use a MongoDB managed by an operator or a managed service, through `database`. See [MongoDB and RabbitMQ](#mongodb-and-rabbitmq). |
| mongodb.affinity | object | `{}` | Empty: members prefer different nodes and zones. |
| mongodb.backup.enabled | bool | `true` | Daily `mongodump` to a volume of its own, in the same cluster. Copy it elsewhere if you need it to survive the cluster. |
| mongodb.backup.keep | int | `7` | Number of dumps kept. |
| mongodb.enabled | bool | `false` | Install MongoDB. `database.serviceURI`, `database.secretRef` and `database.backup_enabled` are then ignored. |
| mongodb.existingAppSecret | string | `""` | Secret with `username`, `password` and `database` for Mzinga. Empty: `<name>-app`, created when missing. |
| mongodb.existingSecret | string | `""` | Secret with `username`, `password` (root user) and `keyfile`. Empty: `<name>-root`, created when missing. |
| mongodb.image.tag | string | `""` | Empty: the subchart's `appVersion`. |
| mongodb.networkPolicy.enabled | bool | `true` | Let only Mzinga connect. It has an effect when the cluster enforces NetworkPolicies, and none otherwise. |
| mongodb.networkPolicy.extraFrom | list | `[]` | Other clients to let in, as NetworkPolicy peers, e.g. `[{podSelector: {matchLabels: {app: my-app}}}]`. |
| mongodb.persistence.size | string | `"8Gi"` | Size of each member's volume. |
| mongodb.persistence.storageClassName | string | `""` | Empty: the cluster's default StorageClass. |
| mongodb.replicas | int | `3` | Members of the replica set: 3, or 1 for a test on a single node. Can grow from 1 to 3, not shrink. |
| monitoring | object | `{"alerts":{"enabled":false,"oldestPendingSeconds":1800,"severity":"warning"},"labels":{},"podMonitor":{"enabled":false,"interval":"30s"}}` | Resources for the Prometheus Operator (its CRDs must be installed). See [Monitoring](#monitoring). |
| monitoring.alerts.enabled | bool | `false` | Create a PrometheusRule with alerts for events that were not delivered or wait too long. Needs mzinga-apps 2.1. |
| monitoring.alerts.oldestPendingSeconds | int | `1800` | Age of the oldest waiting event that raises `MzingaEventsDelayed`, in seconds. With the default retries an event is delivered or given up within about 25 minutes: raise it with `OUTBOX_MAX_ATTEMPTS`. |
| monitoring.alerts.severity | string | `"warning"` | `severity` label of the alerts. |
| monitoring.labels | object | `{}` | Labels of the PodMonitor and PrometheusRule, to match the selectors of your Prometheus, e.g. `release: kube-prometheus-stack`. |
| monitoring.podMonitor.enabled | bool | `false` | Create a PodMonitor that scrapes `/metrics` (port 8888) of every Mzinga pod. |
| nodePool.priority | string | `"Regular"` | `Regular` or `Spot`. `Spot` adds `nodePool.spot.tolerations` and requires Spot nodes in the node affinity of api, backoffice, ws, the sample frontend and sync, using the Spot label of the cloud in `nodePool.spot.cloud`, or of the cloud configured in `storageClasses` (Azure, AWS or Google) when it is empty. The requirement is added to every required node selector term of the workload's `affinity`, or as a new term. |
| nodePool.spot.cloud | string | `""` | `azure`, `aws` or `google`: the cloud whose Spot node label is required. Empty: the cloud configured in `storageClasses`. Set it when `storageClasses` is empty, for example with `persistence.manageVolumes: false`. |
| nodePool.spot.tolerations[0].effect | string | `"NoSchedule"` |  |
| nodePool.spot.tolerations[0].key | string | `"kubernetes.azure.com/scalesetpriority"` |  |
| nodePool.spot.tolerations[0].operator | string | `"Equal"` |  |
| nodePool.spot.tolerations[0].value | string | `"spot"` |  |
| passwordRules | object | `{"history":12,"maxAgeDays":0,"minLength":12,"require":["uppercase","lowercase","number"]}` | What a new password of a Mzinga user needs. Passwords from before go on working. Not for logins with an external provider. Needs Mzinga apps 2.6 or later. |
| passwordRules.history | int | `12` | Not one of the last passwords of the account, the one of today included: how many, from 0 (all are allowed) to 24 (`PASSWORD_HISTORY`). |
| passwordRules.maxAgeDays | int | `0` | Days after which the login asks for a new password, up to 3650 (`PASSWORD_MAX_AGE_DAYS`). `0`: never, the default. Regular changes lead to weaker passwords: only for who has to. |
| passwordRules.minLength | int | `12` | Characters, from 8 to 64 (`PASSWORD_MIN_LENGTH`). |
| passwordRules.require | list | `["uppercase","lowercase","number"]` | At least one of each: `uppercase`, `lowercase`, `number`, `symbol` (`PASSWORD_REQUIRE`). `[]` asks for none. |
| persistence | object | `{"enabled":true,"manageVolumes":true,"volumes":{"basic":{"capacity":"10Gi","mountOptions":["dir_mode=0777","file_mode=0777","uid=1000","gid=1000","mfsymlinks","nobrl"],"reclaimPolicy":"Retain"}}}` | Persistence section describe which volumes and claims will be created |
| persistence.enabled | bool | `true` | Mount the tenant volume in the workloads. `false`: they get an empty folder of the pod instead, and need no ReadWriteMany storage. Only when every file is in cloud storage: the chart refuses it with `storage.provider: local`, `STORAGE_COLLECTIONS`, `kestra.enabled`, `pvc_sync_hook.enabled` or `sampleFrontend.enabled`. It deletes no claim: see [Running without the tenant volume](#running-without-the-tenant-volume). |
| persistence.manageVolumes | bool | `true` | Create the tenant volumes: the `<tenant>-pvc-<name>` claims in `volumes`, the storage classes in `storageClasses` and, with no cloud storage class, the `local` StorageClass and a hostPath PersistentVolume. `false`: the chart creates none of them and the workloads mount the existing claim `<tenant>-pvc-<tenant.tier>`, created outside the chart (for example by Terraform). `pvc_sync_hook` then needs the `basic`, `pro` and `ultra` claims. |
| persistence.volumes | object | `{"basic":{"capacity":"10Gi","mountOptions":["dir_mode=0777","file_mode=0777","uid=1000","gid=1000","mfsymlinks","nobrl"],"reclaimPolicy":"Retain"}}` | Volumes specification |
| podDisruptionBudget.enabled | bool | `true` | Create a PodDisruptionBudget for each workload that runs at least 2 replicas. |
| podDisruptionBudget.maxUnavailable | int | `1` | Pods of a workload that may be unavailable during voluntary disruptions such as node drains. |
| podDisruptionBudget.unhealthyPodEvictionPolicy | string | `"AlwaysAllow"` | Allows evicting pods that aren't ready, so they don't block node drains (Kubernetes 1.27+). |
| privilegedIdentityManagement | object | `{"enabled":false}` | Extra protection for what administrators can do. See [Privileged identity management](#privileged-identity-management). |
| privilegedIdentityManagement.enabled | bool | `false` | The role `admin` needs a second step at login, each administration change asks for a new code, and every administrator gets an email about it (`PRIVILEGED_IDENTITY_MANAGEMENT_ENABLED`). Off by default. API keys and AI assistants can't administer then. Needs a mail service (`sendgridApiKey`) and Mzinga apps 2.6 or later. |
| publicServerURL | string | `"https://admin-demo.mzinga.io"` |  |
| pvc_sync_hook.debug | bool | `false` |  |
| pvc_sync_hook.enabled | bool | `false` |  |
| pvc_sync_hook.name | string | `"mzinga-pvc-sync"` |  |
| pvc_sync_hook.tolerations | list | `[]` |  |
| rabbitmq | object | `{"affinity":{},"config":"vm_memory_high_watermark.absolute = 300MB\ndisk_free_limit.absolute = 500MB\n","enabled":false,"existingSecret":"","image":{"registry":"docker.io","repository":"rabbitmq","tag":""},"imagePullSecrets":[],"name":"rabbitmq","networkPolicy":{"enabled":true,"extraFrom":[]},"nodeSelector":{},"persistence":{"size":"4Gi","storageClassName":""},"resources":{"limits":{"memory":"512Mi"},"requests":{"cpu":"50m","memory":"256Mi"}},"tolerations":[]}` | Single RabbitMQ installed with the chart, for minimal setups, tests and small volumes. For anything else use a RabbitMQ managed by an operator or a managed service. See [MongoDB and RabbitMQ](#mongodb-and-rabbitmq). |
| rabbitmq.config | string | `"vm_memory_high_watermark.absolute = 300MB\ndisk_free_limit.absolute = 500MB\n"` | Lines added to `rabbitmq.conf`. Publishers wait above the memory limit; keep it well below `resources.limits.memory`. |
| rabbitmq.enabled | bool | `false` | Install RabbitMQ and set `RABBITMQ_URL` for Mzinga. |
| rabbitmq.existingSecret | string | `""` | Secret with `username`, `password` and `url` (`amqp://<username>:<password>@<name>:5672`). Empty: `<name>-app`, created when missing. RabbitMQ reads the user only at its first start. |
| rabbitmq.image.tag | string | `""` | Empty: the subchart's `appVersion`. |
| rabbitmq.networkPolicy.enabled | bool | `true` | Let only Mzinga connect. It has an effect when the cluster enforces NetworkPolicies, and none otherwise. |
| rabbitmq.networkPolicy.extraFrom | list | `[]` | Other clients to let in (also to the management port), such as your event consumers, as NetworkPolicy peers, e.g. `[{podSelector: {matchLabels: {app: my-app}}}]`. |
| rabbitmq.persistence.storageClassName | string | `""` | Empty: the cluster's default StorageClass. |
| relay | object | `{"affinity":{},"image":{"registry":"","repository":"","tag":""},"mode":"app","name":"mzinga-relay","replicas":1,"resources":{"limits":{"cpu":0.5,"memory":"500Mi"},"requests":{"cpu":0.1,"memory":"250Mi"}},"tolerations":[]}` | Outbox relay: the loop in Mzinga that delivers events to webhooks and RabbitMQ. See [Outbox relay](#outbox-relay). |
| relay.image | object | `{"registry":"","repository":"","tag":""}` | Image of the dedicated Deployment. Empty fields use `api.image`. |
| relay.mode | string | `"app"` | Where the relay runs. `app`: in the api and backoffice pods (each event is still taken by one pod). `dedicated`: in a separate Deployment `relay.name` with the api image, and off everywhere else. |
| relay.replicas | int | `1` | Replicas of the dedicated Deployment. More than one is safe and shares the work. |
| restart | object | `{"enabled":true,"serviceAccount":{"imagePullSecrets":[],"name":""}}` | Rolling restart of api and backoffice from Mzinga: the dashboard "Restart instance" button and `POST /api/management/v1/instances/restart`. See "Restarting an instance" in the mzinga-apps README. |
| restart.enabled | bool | `true` | Give api and backoffice a ServiceAccount with a Role that can only `get` and `patch` their own Deployments. When `storage.serviceAccount` is set, that ServiceAccount gets the Role instead. |
| restart.serviceAccount.imagePullSecrets | list | `[]` | Image pull secrets for the created ServiceAccount, e.g. `[{name: acr-pull}]`. Needed when the namespace's `default` ServiceAccount carries the pull secrets for the Mzinga images. |
| restart.serviceAccount.name | string | `""` | ServiceAccount to create. Defaults to `<release>-mzinga`. |
| rolloutOnEveryUpgrade | bool | `false` | Recreate every pod on every upgrade, even when nothing changed (the chart's former behaviour). Otherwise pods restart only when their spec or their ConfigMaps change. |
| sampleFrontend.affinity | object | `{}` | Affinities for MZinga frontend service |
| sampleFrontend.enabled | bool | `false` | Enable sample frontend for MZinga |
| sampleFrontend.hostname | string | `""` | Public hostname. Empty: `sample-fe-<tenant>.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| sampleFrontend.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| sampleFrontend.image.registry | string | `"newesissrl.azurecr.io"` |  |
| sampleFrontend.image.repository | string | `"mzinga/payload/sample-frontend"` |  |
| sampleFrontend.image.tag | string | `""` |  |
| sampleFrontend.ingress.annotations."cert-manager.io/cluster-issuer" | string | `"letsencrypt-production"` |  |
| sampleFrontend.ingress.annotations."kubernetes.io/ingress.allow-http" | string | `"false"` |  |
| sampleFrontend.ingress.annotations."kubernetes.io/tls-acme" | string | `"true"` |  |
| sampleFrontend.ingress.class | string | `"nginx"` | Name of the ingress class that will be used when creating frontend ingress resource. |
| sampleFrontend.name | string | `"mzinga-sample-fe"` |  |
| sampleFrontend.replicas | int | `1` |  |
| sampleFrontend.tolerations | list | `[]` |  |
| sampleFrontend.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| scheduler | object | `{"affinity":{},"image":{"registry":"","repository":"","tag":""},"intervalMs":null,"mode":"app","name":"mzinga-scheduler","replicas":1,"resources":{"limits":{"cpu":0.5,"memory":"500Mi"},"requests":{"cpu":0.1,"memory":"250Mi"}},"tolerations":[]}` | Scheduled tasks (Admin → Scheduled Tasks): a loop in Mzinga fires each task on its cron schedule. |
| scheduler.image | object | `{"registry":"","repository":"","tag":""}` | Image of the dedicated Deployment. Empty fields use `api.image`. |
| scheduler.intervalMs | int | `nil` | How often the loop looks for due tasks, in milliseconds (`SCHEDULER_INTERVAL_MS`). Empty: Mzinga's default, 60000. |
| scheduler.mode | string | `"app"` | Where the loop runs. `app`: in the api and backoffice pods (each slot still fires once). `dedicated`: in a separate Deployment `scheduler.name` with the api image, and off in api and backoffice. `off`: nowhere (no scheduled task fires). |
| scheduler.replicas | int | `1` | Replicas of the dedicated Deployment. More than one is safe (each slot fires once) and only adds availability. |
| secret | string | `""` | MZINGA_SECRET of api and backoffice (sessions and encryption keys). Required unless `credentials.existingSecret` is set. Use a long random value, e.g. `openssl rand -hex 32`. |
| sendgridApiKey | string | `""` |  |
| storage | object | `{"config":{},"podLabels":{},"provider":"local","secretRef":"","serviceAccount":{"annotations":{},"create":false,"name":""}}` | Where api and backoffice store uploaded files. See "File Storage" in the mzinga-apps README. |
| storage.config | object | `{}` | Non-secret settings, passed as environment variables to api and backoffice, e.g. S3_BUCKET, S3_REGION, AZURE_STORAGE_CONTAINER_NAME, GCS_BUCKET, STORAGE_SIGNED_URL_EXPIRES_SECONDS. Credentials are rejected here: put them in the Secret named by `secretRef`. |
| storage.podLabels | object | `{}` | Extra labels for api and backoffice pods, e.g. `azure.workload.identity/use: "true"`. |
| storage.provider | string | `"local"` | `local` (the tenant persistent volume), `s3`, `azure` or `gcs`. |
| storage.secretRef | string | `""` | Name of an existing Secret with storage credentials, loaded with envFrom (e.g. S3_ACCESS_KEY_ID and S3_SECRET_ACCESS_KEY, AZURE_STORAGE_CONNECTION_STRING, GCS_CREDENTIALS). Leave empty when using workload identity. |
| storage.serviceAccount.annotations | object | `{}` | Annotations for the created service account, e.g. `eks.amazonaws.com/role-arn`, `iam.gke.io/gcp-service-account` or `azure.workload.identity/client-id`. |
| storage.serviceAccount.create | bool | `false` | Create a service account for api and backoffice (for IRSA, GKE or Azure workload identity). |
| storage.serviceAccount.name | string | `""` | Service account to create or use. Defaults to `<release>-storage` when `create` is true. |
| storageClasses | object | `{"aws":{},"azure":{},"google":{}}` | Storage classes to be created for MZinga deployment. |
| storageClasses.aws | object | `{}` | Storage classes to use AWS Elastic File system. refer to this documentation: https://aws.amazon.com/blogs/containers/introducing-efs-csi-dynamic-provisioning/ |
| storageClasses.azure | object | `{}` | Storage classes to use Azure file shares. Refer to this documentation: https://learn.microsoft.com/en-us/azure/aks/azure-csi-files-storage-provision |
| storageClasses.google | object | `{}` | Storage classes to use Google Filestore. refer to this documentation: https://cloud.google.com/filestore/docs/csi-driver#storage-class |
| sync.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].key | string | `"mzinga.io/tenants"` |  |
| sync.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].operator | string | `"In"` |  |
| sync.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].values[0] | string | `"true"` |  |
| sync.enabled | bool | `false` |  |
| sync.env | string | `"prod"` |  |
| sync.existingSecret | string | `""` | Name of an existing Secret with MZINGA_API_KEY, REPOSITORY_PAT and ZITADEL_BEARER_TOKEN for the sync service. When set, `sync.mzinga.apiKey`, `sync.repository.pat` and `sync.zitadel.bearerToken` are ignored. |
| sync.hostname | string | `""` | Public hostname. Empty: `sync.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| sync.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| sync.image.registry | string | `"newesissrl.azurecr.io"` |  |
| sync.image.repository | string | `"mzinga-to-zitadel"` |  |
| sync.image.tag | string | `""` |  |
| sync.mzinga.apiKey | string | `""` | API client key of the sync service (Admin > API clients). Required with `sync.enabled`, unless `sync.existingSecret` is set. |
| sync.name | string | `"mzinga-to-zitadel"` |  |
| sync.nodePool.priority | string | `"Regular"` |  |
| sync.nodePool.spot.tolerations[0].effect | string | `"NoSchedule"` |  |
| sync.nodePool.spot.tolerations[0].key | string | `"kubernetes.azure.com/scalesetpriority"` |  |
| sync.nodePool.spot.tolerations[0].operator | string | `"Equal"` |  |
| sync.nodePool.spot.tolerations[0].value | string | `"spot"` |  |
| sync.otel.consoleExporter | string | `"1"` |  |
| sync.otel.disableTracing | string | `"0"` |  |
| sync.otel.logLevel | string | `"debug"` |  |
| sync.replicas | int | `1` |  |
| sync.repository.baseUrl | string | `"https://dev.azure.com/newesis/Code%20Name%20MZinga"` |  |
| sync.repository.commitsUrl | string | `"/_apis/git/repositories/infrastructure/commits?searchCriteria.%24top=1&searchCriteria.itemVersion.version=main&api-version=7.1-preview.1"` |  |
| sync.repository.instancesUrl | string | `"/_apis/git/repositories/infrastructure/items?download=false&api-version=7.1-preview.1&scopePath=/__instances__/mzinga-prod.tfvars.json"` |  |
| sync.repository.pat | string | `""` |  |
| sync.repository.pushesUrl | string | `"/_apis/git/repositories/infrastructure/pushes?api-version=7.1-preview.2"` |  |
| sync.repository.queueUrl | string | `"/_apis/pipelines/59/runs?api-version=7.1-preview.1"` |  |
| sync.resources.limits.cpu | int | `1` |  |
| sync.resources.limits.memory | string | `"500Mi"` |  |
| sync.resources.requests.cpu | float | `0.5` |  |
| sync.resources.requests.memory | string | `"250Mi"` |  |
| sync.tolerations | list | `[]` |  |
| sync.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| sync.zitadel.bearerToken | string | `""` |  |
| telemetry.exporter_otlp_endpoint | string | `"http://opentelemetry-collector-mzinga.monitoring:4318"` |  |
| telemetry.tempo_service_name | string | `"tempo.monitoring"` |  |
| tenant.email | string | `"info@mzinga.io"` |  |
| tenant.env | string | `"prod"` |  |
| tenant.firstName | string | `"sample"` |  |
| tenant.lastName | string | `"tenant"` |  |
| tenant.name | string | `"demo"` |  |
| tenant.password | string | `""` | Password of the first admin user, created by the first-user hook when the local login is enabled (`DISABLE_LOCAL_STRATEGY` "0", the default, in `backoffice.customization`, either name). Required in that case. It has to keep the `passwordRules`. |
| tenant.site.bottomCardList.tag | string | `"people"` |  |
| tenant.site.bottomCardList.title | string | `"Our People"` |  |
| tenant.site.description | string | `"Demo frontend"` |  |
| tenant.site.formPage.slug | string | `"contact-us"` |  |
| tenant.site.formPage.title | string | `"Contact Us"` |  |
| tenant.site.formPage.uri | string | `"/contact-us"` |  |
| tenant.site.title | string | `"Demo frontend"` |  |
| tenant.site.titleSuffix | string | `"Demo frontend"` |  |
| tenant.site.topCardList.tag | string | `"services"` |  |
| tenant.site.topCardList.title | string | `"Our Services"` |  |
| tenant.site.topPage.slug | string | `"about-us"` |  |
| tenant.site.topPage.title | string | `"About Us"` |  |
| tenant.site.topPage.uri | string | `"/about-us"` |  |
| tenant.tier | string | `"basic"` | `basic`, `pro`, `ultra` or `custom`. Sets replicas and autoscaling, the backup frequency and the tenant volume (`persistence.volumes.<tier>`). `custom` uses the `customTier` settings. |
| tolerations | list | `[]` |  |
| topologySpread.enabled | bool | `true` | Spread the pods of each workload across nodes and zones. |
| topologySpread.maxSkew | int | `1` |  |
| topologySpread.topologyKeys | list | `["kubernetes.io/hostname","topology.kubernetes.io/zone"]` | Topology domains to spread across. Zones only apply to clusters with zone labels. |
| topologySpread.whenUnsatisfiable | string | `"ScheduleAnyway"` | `ScheduleAnyway` is a preference: pods still start on single-node or single-zone clusters. |
| ws.affinity | object | `{}` | Affinities for MZinga websocket service |
| ws.allowedOrigins | list | `[]` | Origins whose session cookie is accepted when a socket connects (`REALTIME_ALLOWED_ORIGINS`), e.g. `https://www.example.com`. Tokens and API keys work from any origin. |
| ws.autoscaling | object | `{"enabled":null,"maxReplicas":null,"minReplicas":null}` | HPA settings. Empty values use the tenant tier defaults: pro 3-5 replicas, ultra `replicas`-7, basic no HPA. Set `enabled: true` and `maxReplicas` to autoscale on the basic tier. |
| ws.collections | list | `[]` | Collections clients may subscribe to (`REALTIME_COLLECTIONS`). Empty: any collection the client can read. |
| ws.connectionLimits | object | `{"perClient":100,"requestsPerSecond":20}` | Limits per client IP address on the ws Ingress (ingress-nginx `limit-connections` and `limit-rps`; not applied with `exposure.type: gateway`). 0 turns a limit off. Clients behind one NAT or proxy share an address, so keep them generous. |
| ws.connectionLimits.perClient | int | `100` | Open connections per client address. |
| ws.connectionLimits.requestsPerSecond | int | `20` | Requests per second per client address (handshakes and long-polling requests; a WebSocket counts once). Bursts up to 5 times this are allowed. |
| ws.customization | object | `{}` |  |
| ws.defaultCollections | list | `["alerts"]` | Collections every socket is subscribed to when it connects (`REALTIME_DEFAULT_COLLECTIONS`). `alerts` keeps clients of the earlier WebSocket service working without sending `subscribe`. |
| ws.enabled | bool | `false` | Enable the real-time (WebSocket) deployment: the api image with `MZINGA_MODE=realtime`. See [Real-time](#real-time). |
| ws.hostname | string | `""` | Public hostname. Empty: `ws-<tenant>.<basedns>`. Can use templates, e.g. `"{{ .Values.tenant.name }}.example.com"`. |
| ws.httpRoute | object | `{"annotations":{},"timeouts":{}}` | HTTPRoute settings, used when `exposure.type` is `gateway`. `timeouts` is the Gateway API HTTPRouteTimeouts object, e.g. `{request: 600s}`. |
| ws.image | object | `{"registry":"","repository":"","tag":""}` | Image. Empty fields use `api.image`. |
| ws.ingress.annotations."cert-manager.io/cluster-issuer" | string | `"letsencrypt-production"` |  |
| ws.ingress.annotations."kubernetes.io/ingress.allow-http" | string | `"false"` |  |
| ws.ingress.annotations."kubernetes.io/ingress.class" | string | `"nginx"` |  |
| ws.ingress.annotations."kubernetes.io/tls-acme" | string | `"true"` |  |
| ws.ingress.annotations."nginx.ingress.kubernetes.io/affinity" | string | `"cookie"` |  |
| ws.ingress.annotations."nginx.ingress.kubernetes.io/proxy-body-size" | string | `"1m"` |  |
| ws.ingress.annotations."nginx.ingress.kubernetes.io/proxy-read-timeout" | string | `"7200"` |  |
| ws.ingress.annotations."nginx.ingress.kubernetes.io/proxy-send-timeout" | string | `"7200"` |  |
| ws.ingress.annotations."nginx.ingress.kubernetes.io/session-cookie-name" | string | `"mzinga-ws"` |  |
| ws.name | string | `"mzinga-ws"` |  |
| ws.otel_console_exporter | string | `"1"` |  |
| ws.otel_log_level | string | `""` |  |
| ws.readDelayMs | int | `2000` | Wait after each change before reading it, in milliseconds (`REALTIME_READ_DELAY_MS`), so the secondaries have applied it. |
| ws.replicas | int | `1` |  |
| ws.resources.limits.cpu | int | `1` |  |
| ws.resources.limits.memory | string | `"500Mi"` |  |
| ws.resources.requests.cpu | float | `0.5` |  |
| ws.resources.requests.memory | string | `"250Mi"` |  |
| ws.tolerations | list | `[]` |  |
| ws.topologySpreadConstraints | list | `[]` | Replaces the default `topologySpread` constraints for this workload. |
| zitadel_database.backup_enabled | bool | `false` |  |
| zitadel_database.configmap_scripts | string | `"zitadel-db-jobs-scripts"` |  |
| zitadel_database.debug | bool | `true` |  |
| zitadel_database.name | string | `"zitadel-db"` |  |
| zitadel_database.psql_host | string | `"postgresql-hl.zitadel"` |  |
| zitadel_database.psql_port | string | `"5432"` |  |
| zitadel_database.psql_postgres_password | string | `""` | Required when `zitadel_database.backup_enabled` is true. |
| zitadel_database.psql_postgres_user | string | `"postgres"` |  |
| zitadel_database.secret | string | `"zitadel-database-jobs-secret"` |  |
| zitadel_database.tolerations | list | `[]` |  |
