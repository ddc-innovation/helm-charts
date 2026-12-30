# Agentic TestOps

This chart migrates Agentic TestOps from Docker Compose on `192.168.250.16`
to the Rancher-managed RKE2 cluster. It preserves the current API, gRPC,
Celery worker, Flower, and Redis behavior while removing the shared Docker
PostgreSQL and Redis dependencies.

## Workloads

| Component | Kubernetes resource | Production image |
| --- | --- | --- |
| API and gRPC | two-replica Deployment, `testops-api` ClusterIP Service | `harbor.dinecodetalkers.com/agentic-testops/api@sha256:...` |
| Celery | two-replica Deployment | `harbor.dinecodetalkers.com/agentic-testops/worker@sha256:...` |
| Flower | Deployment, ClusterIP Service, optional Longhorn PVC | `harbor.dinecodetalkers.com/agentic-testops/flower@sha256:...` |
| Redis | single-replica StatefulSet and Longhorn PVC | `harbor.dinecodetalkers.com/agentic-testops/redis@sha256:...` |

Production digests published by the guarded migration flow:

- API: `sha256:3aed22440dbcc0034d41a91219dcae6c5938d4116782c123d9e35f6ac6795651`
- worker: `sha256:9ff574413c176fde33216f20fb767001d4ebaa92a927cac0ac4fe2b39a662dc9`
- Flower: `sha256:a7ded9d1eb3f983ea4c67cf7e9c804ee8e48ceb86845e0de20367a77f57e7b9f`
- Redis: `sha256:d6d5ee5b4daa901c73eeb8d61a1565e9d2d327a7dd72f243eb6a4fbb9c81be7d`

The chart creates no Secret and no PostgreSQL workload. Images must be pinned
by immutable Harbor digest. The build flow tags both API and worker images with
`v<version>` from the TestOps source `pyproject.toml`. The release flow sets
`api.image.tag` and `worker.image.tag` to that version and retains the verified
digests, rendering `repository:v<version>@sha256:<digest>`. Flower and Redis
remain on their existing digest references.

The API service exposes HTTP `8000` and gRPC `50051`. With the production
release name and namespace, App Factory uses
`dns:///testops-api.testops.svc.cluster.local:50051`.

## Database contract

The source `testops` database is currently in the shared App Factory
PostgreSQL 16.15 container. It uses pgvector 0.8.6. The target is a dedicated
`testops` database on centralized PostgreSQL 19 with separate owner and
least-privilege `testops_runtime` roles. Applications connect only through
`postgres.dinecodetalkers.com:5432` (shared PgBouncer).

`agentic-testops-runtime` supplies `POSTGRES_PASSWORD` and application/cloud
credentials. Non-secret database coordinates are chart values. Do not place
the source `postgres` superuser credential in Kubernetes.

Database schema/data migration is a separate guarded ActionFlow. The chart
does not run migrations from API pods.

`config.LLM_INCLUDE_TEMPERATURE` defaults to `"false"`. The shared ConfigMap
supplies it to both the API and worker Deployments.

## Redis contract

Docker TestOps currently shares App Factory Redis through the `redis` network
alias. Rancher receives a dedicated, NetworkPolicy-protected Redis StatefulSet
with AOF persistence. The application currently supports host/port but no
Redis password variable, so Redis authentication is not enabled in this
migration chart. Drain Celery before cutover; do not copy transient queue keys
from the shared source Redis.

## Required pre-existing objects

Create these from Vault before installation:

- `agentic-testops-runtime` with `POSTGRES_PASSWORD`, cloud credentials,
  Keycloak client credentials, and other application secrets;
- `harbor-agentic-testops-pull`, type `kubernetes.io/dockerconfigjson`, scoped
  to pull only from the private `agentic-testops` Harbor project.

## Validation

```bash
digest=sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
helm lint charts/agentic-testops \
  -f charts/agentic-testops/values-prod.yaml \
  --set-string api.image.digest="$digest" \
  --set-string worker.image.digest="$digest" \
  --set-string api.image.tag=v0.1.0 \
  --set-string worker.image.tag=v0.1.0 \
  --set-string flower.image.digest="$digest" \
  --set-string redis.image.digest="$digest"

bash charts/agentic-testops/ci/check.sh
```

## Cutover and rollback

1. Rehearse the PostgreSQL 16-to-19 dump/restore and compare all table counts.
2. Deploy under a temporary route and validate OIDC, API health, gRPC, Celery,
   Flower, S3, LLM/embedding calls, and vector queries.
3. Announce a write freeze, drain Celery, stop only the Docker TestOps API,
   workers, and Flower, then take the final single-database dump.
4. Restore and verify the centralized database, deploy the pinned chart, and
   switch the production route to Rancher.
5. Retain the Docker containers and source database as the rollback point.

Rollback is routing-first and is safe only while the old database remains an
authoritative consistent point. Writes accepted on PostgreSQL 19 require an
explicit reconciliation plan before returning traffic to Docker.
