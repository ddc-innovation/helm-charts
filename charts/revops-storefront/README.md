# RevOps Storefront Helm chart

This chart converts the production `docker-compose.yml` in
`ddc-innovation/revops-storefront` to Kubernetes workloads. It deploys the
ASP.NET Core API and the Nginx/React web image, using **external MySQL**.
It does not install MySQL, Redis, Keycloak, or AWS infrastructure.

## Compose to Kubernetes mapping

| Compose resource | Chart resource |
| --- | --- |
| `api` image (port 8080) | API Deployment, ClusterIP Service `api`, ServiceAccount |
| `web` image (port 80) | Web Deployment and ClusterIP Service |
| `revops-dataprotection` volume | Retained PVC or an existing PVC for `/var/cache/revops-dataprotection` |
| `.env` | Non-secret `api.env` / `web.env` plus an existing API Secret |
| web host port 80 | Optional Ingress to the web Service |

The current web image proxies `/api/` and `/health/` to **`api:8080`**. The API
Service therefore has that fixed name and port. Install one RevOps release in a
dedicated namespace; another `api` Service in that namespace would collide.
The web image serves the SPA and renders its CSP template at container start.
Its `SHAREPOINT_TENANT_HOST` is derived from
`api.env.SharePoint__TenantHost`, matching the Compose behavior; the chart
uses `sharepoint.invalid` while that setting is empty.

## Identity provider

Set `identity.provider` to `keycloak` or `cognito` for each release. Use images
that support the storefront contract in `docs/identity-providers.md`.
Start with [Keycloak](values-render.yaml) or [Cognito](values-cognito.yaml).
Both examples use placeholder image digests. The chart renders only the
selected provider. Configure user memberships in the provider and keep the
Cognito group-to-role mapping in Helm.

Set `identity.redirectUri` to the registered SPA callback. Set
`identity.logoutUri` to the registered sign-out URL and use the default
`identity.scope` of `openid profile email` unless the provider requires
additional scopes. Enter the issuer and public SPA client ID in the selected
provider's `authority` and `clientId` fields.

- **Keycloak** uses the realm issuer and requires the API client ID in
  `identity.keycloak.audience`. Leave `clientRolesAudience` empty to read
  client roles from that audience. Enable `acceptLegacyRoleClaims` only
  during a legacy-role migration.
- **Cognito** uses the user pool issuer and a separate hosted login origin
  in `identity.cognito.domain`. Supply at least one exact group name under
  `groupRoles` with a value of `Growth`, `Team Lead`, `Expert`, `Finance` or
  `Admin`. Leave `resource` empty for client-ID validation alone. A configured
  resource becomes both the browser request resource and the API audience.
  With `requireEmailClaim: true`, configure a Cognito V2/V3 pre-token
  generation trigger to include verified email in access tokens.

The API loads `/app/config/identity.json` through `REVOPS_IDENTITY_CONFIG`.
The SPA reads `/auth-config.js` from `/usr/share/nginx/html/auth-config.js`.
The public file contains only browser settings. Keep credentials in the
existing Secret. Nginx receives the realm origin or the Cognito hosted
domain as `KEYCLOAK_ORIGIN`. Each Deployment has a checksum of its own
ConfigMap. A provider change rolls both pods. A group mapping change rolls
the API alone.

When upgrading, move identity settings from `api.env.Oidc__*` and
`web.env.KEYCLOAK_ORIGIN` to `identity`. Remove the old keys from any
overlays and use fresh merged values. Review saved report ownership and
audit identities before switching providers because the user's subject
identifier changes.

## Rancher on Innonet

Use `values-rancher.yaml` for the existing Innonet MySQL database, Harbor and
Longhorn. The default values and EKS instructions below remain available for AWS.
Use the dedicated `revops` namespace. Provision `harbor-revops-pull`,
`revops-api-credentials` and `revops-sharepoint` outside Helm. The API Secret
must include the existing MySQL connection string, public ID salt and SharePoint
configuration. The certificate Secret must contain `revops-api.pfx`.

For a migration, copy the Docker Data Protection key ring into an existing
Longhorn claim before starting the API. Use the same public hostname and OIDC
settings in the Helm values. During parallel validation, leave the Rancher
StackAI and Capture Intelligence workers disabled. After the Docker API stops,
enable both on Rancher with the existing token and settings in the API Secret.

```bash
helm upgrade --install revops charts/revops-storefront --namespace revops \
  -f charts/revops-storefront/values-rancher.yaml \
  --set deployment.enabled=true --set api.keyRing.existingClaim=revops-keys \
  --set-string api.image.digest="$API_DIGEST" --set-string web.image.digest="$WEB_DIGEST" \
  --wait --timeout 10m
```

pfSense terminates HTTPS on 443 and forwards HTTP to the Traefik workers on
port 80 with the original Host header and `X-Forwarded-Proto: https`. The web
service listens on port 80 and proxies requests to the internal `api:8080`.
For the Innonet release, use the RevOps Rancher migration workflow in
`digin-automation` to publish the Docker images, deploy and activate workers.

## EKS prerequisites

1. Provision RDS MySQL and migrate the `revops` schema. The app also reads
   `ddc.subsidiaries` through `revops.subsidiaries`; provide that table/view and
   the required SELECT grant on the target RDS instance before rollout. The
   production source requires MySQL 8.4 compatibility. Run the schema migration
   once before updating the application, as required by the source release
   runbook. Do not enable development schema auto-creation in AWS.
2. Build both images from the **repository root** as Docker context, using
   `backend/Dockerfile` and `frontend/Dockerfile`. Push to ECR and set the
   repository, tag and digest of each image in values.
3. Build the web image with `VITE_API_MODE=http` and
   `VITE_API_BASE_URL=/api/v1`. The optional `VITE_ENTRA_*` and
   `VITE_PARTNER_APP_URL` settings are build-time args. The chart supplies
   the identity configuration at runtime.
4. Create `api.existingSecret` outside this chart. It must have
   `ConnectionStrings__RevOps` (RDS endpoint, `revops` DB, TLS-enabled connection)
   and `RevOps__PublicIdPrefixSalt`. Add `StackAI__ApiToken` only when its
   integration is enabled, and certificate credentials only when SharePoint is
   enabled. Do not commit a values file containing these values.
5. Configure the selected provider, SPA callback and public origin for
   this environment. Give the API network access to RDS and to its external
   integrations. The browser must reach the selected provider's login endpoint.
6. For EKS Auto Mode, create an ALB `IngressClass` / `IngressClassParams` and
   configure certificate, subnets and DNS outside this chart. Set
   `ingress.className` to the class name you created.

The API's `IDistributedCache` currently uses a **MySQL table**. ElastiCache is
not a prerequisite for this chart. Moving that cache to ElastiCache would be a
separate application change.

## Data Protection keys and replicas

The API stores ASP.NET Data Protection keys in
`/var/cache/revops-dataprotection`. These keys protect saved Graph tokens and
sign paging cursors. The chart defaults to one API replica and a retained
ReadWriteOnce PVC; a single-replica rollout uses `Recreate` to avoid competing
mounts. Select an EKS Auto Mode compatible StorageClass or supply an existing
claim. Retain and back up the key ring alongside the database.

To use more than one API replica, supply an **existing, tested ReadWriteMany
claim** shared by every replica and set `api.keyRing.multiReplicaShared=true`.
The chart refuses a multi-replica render without those settings. Test key
continuity across rollouts before increasing replicas. The source application
also runs long-lived StackAI workers inside API pods; keep `StackAI__Enabled=false`
until shutdown/retry behavior has been exercised under rolling deployments.

## Install

`values-render.yaml` and `values-cognito.yaml` are for render validation.
Make a private environment-specific values file with real ECR image
references and non-secret endpoints. Set `deployment.enabled=true` only after
the prerequisites are ready. The chart does not create the API Secret.

```bash
helm lint charts/revops-storefront -f charts/revops-storefront/values-render.yaml
helm template revops charts/revops-storefront \
  --namespace revops-dev \
  -f charts/revops-storefront/values-render.yaml

helm lint charts/revops-storefront -f charts/revops-storefront/values-cognito.yaml
helm template revops charts/revops-storefront \
  --namespace revops-dev \
  -f charts/revops-storefront/values-cognito.yaml

helm upgrade --install revops charts/revops-storefront \
  --namespace revops-dev --create-namespace \
  -f /secure/path/values-revops-dev.yaml \
  --wait --atomic
```

Set `api.serviceAccount.name` to the name used by the Sceptre-managed EKS Pod
Identity association if the API uses AWS services. The chart creates the
ServiceAccount but does not grant IAM permissions. AWS credentials should come
from Pod Identity, not from static keys in the API Secret.

## Release order

Build and test both images; push them to ECR; back up and validate the RDS
database; run the application's **schema migration** once with its own
credentials and lock; deploy the chart using pinned image digests; check
`/health/live`, `/health/ready`, an authenticated login, and an API database
read. The readiness endpoint currently checks for a configured connection
string, not a live RDS query, so the database read is an essential release gate.

`backend/Migration.Dockerfile` and `docker-compose.migration.yml` package a
Salesforce/TechnoMile **data import** CLI. They are not the routine schema
migration step and are intentionally not a Helm pre-upgrade hook. Run that import
separately only when its source files and cutover procedure are ready.

The optional SharePoint PFX can be supplied with
`api.sharePointCertificate.existingSecret`. Its Secret must contain the
`api.sharePointCertificate.key` entry. The chart mounts it read-only at the
path used by the source Compose file.
