# App Factory Helm chart

This chart moves App Factory from Docker Compose to Rancher/RKE2 without
embedding PostgreSQL. It deploys the FastAPI service, Celery worker, and Redis,
and routes the public hostname through Traefik.

The chart is deliberately gated. Rendering fails until immutable Harbor image
digests and a Rancher-reachable TestOps endpoint are supplied. It never creates
a Secret, runs a database migration, or deploys PostgreSQL.

## Migration findings

- The current application images are local `latest` tags without registry
  digests. Capture those exact image IDs into Harbor before changing Docker.
- The current PostgreSQL 16 database uses `vector` 0.8.6. The centralized
  PostgreSQL 19 server must provide a compatible pgvector extension first.
- The Docker database container is shared by other applications. Migrating App
  Factory does not authorize stopping or removing that container or its volume.
- The uploads volume was empty at discovery, but the chart retains a small
  Longhorn PVC until object-storage-only operation is verified. The production
  overlay creates a distinct `uploads-rwx` `ReadWriteMany` claim; Longhorn
  implements that mode through its share-manager NFSv4.1 path. The initial
  deployment runs two API replicas with preferred cross-node anti-affinity.
- Redis contained a small amount of transient state. Perform a queue drain or
  an explicit Redis transfer decision at cutover.
- The captured API image's static frontend contains the production API origin.
  For the temporary test hostname, the chart can copy those static files into
  an `emptyDir` and replace only that compiled origin before the API starts.
  The Harbor image stays immutable. Replace this migration bridge with a
  same-origin source build once the source repository has approved CI access.
- App Factory already uses centralized INNONET Keycloak; this migration does
  not deploy or migrate Keycloak. The chart replaces only the Docker-specific
  internal alias with the Rancher-reachable centralized URL. The separate
  TestOps address `http://api:50051` still needs a Kubernetes-reachable
  replacement.

## Required images

Publish and scan these repositories in Harbor, then deploy by digest:

```text
harbor.dinecodetalkers.com/app-factory/api@sha256:...
harbor.dinecodetalkers.com/app-factory/worker@sha256:...
harbor.dinecodetalkers.com/app-factory/redis@sha256:...
```

The API and worker should ultimately be rebuilt from their source repository.
The first migration can capture the exact local Docker image IDs into Harbor so
the Rancher deployment is byte-for-byte consistent with the running workload.

## Pre-existing Secrets

Create `harbor-app-factory-pull` as a registry pull Secret and create
`app-factory-runtime` from Vault before installing. The runtime Secret uses
application environment-variable names as keys. At minimum it must contain:

```text
DATABASE_URL
REDIS_URL
REDIS_PASSWORD
KEYCLOAK_CLIENT_SECRET
```

Add the cloud, model-provider, storage, and TestOps credential keys used by the
selected environment. Do not place their values in this public repository.

`DATABASE_URL` must use the shared PgBouncer client endpoint
`postgres.dinecodetalkers.com:5432/appfactory` and the least-privilege
`appfactory_runtime` role prepared in Vault. The application expects the
`postgresql+asyncpg` URL scheme. `REDIS_URL` must point to the chart's Redis
Service and include the password from `REDIS_PASSWORD`.

## Database gate

Before any application rollout:

1. Install and test pgvector for PostgreSQL 19.
2. Enable TLS and verified client connections.
3. Confirm firewall and `pg_hba.conf` access from every Rancher worker.
4. Create a dedicated owner/login and `appfactory` database.
5. Take a consistent backup of only the App Factory database.
6. Restore into a staging database, recreate `vector`, and validate row counts,
   schema migrations, vector indexes, and application queries.
7. Perform the production import during an approved write freeze.

The chart fixes `RUN_MIGRATIONS=false`. Schema changes are a separate guarded
ActionFlow after a backup, never an API Pod startup side effect.

## Render locally

```bash
DIGEST=sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
helm lint charts/app-factory \
  --set-string api.image.digest="$DIGEST" \
  --set-string worker.image.digest="$DIGEST" \
  --set-string redis.image.digest="$DIGEST" \
  --set-string config.TESTOPS_ENDPOINT=dns:///testops-api.testops.svc.cluster.local:50051

helm template app-factory charts/app-factory \
  --namespace app-factory \
  --set-string api.image.digest="$DIGEST" \
  --set-string worker.image.digest="$DIGEST" \
  --set-string redis.image.digest="$DIGEST" \
  --set-string config.TESTOPS_ENDPOINT=dns:///testops-api.testops.svc.cluster.local:50051
```

## Cutover order

1. Publish and scan immutable images in Harbor.
2. Prepare centralized PostgreSQL and perform a staging restore rehearsal.
3. Create the namespace, pull Secret, and Vault-backed runtime Secret.
4. Install the chart under a temporary validation hostname.
5. Validate OIDC, TestOps gRPC, model providers, S3/object storage, API health,
   Celery processing, and database/vector queries.
6. Freeze writes, take the final database backup, restore, and validate.
7. Switch the production route to Rancher.
8. Observe before disabling only the App Factory API/worker/Redis containers.
   Keep the shared Docker PostgreSQL container running.
9. Roll back routing immediately if validation fails.
