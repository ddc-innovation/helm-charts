#!/usr/bin/env bash
set -euo pipefail

chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rendered="$(mktemp)"
trap 'rm -f "$rendered"' EXIT

helm lint "$chart_dir" -f "$chart_dir/values-render.yaml"
helm template revops "$chart_dir" --namespace revops-dev \
  -f "$chart_dir/values-render.yaml" > "$rendered"

grep -q '^kind: Deployment$' "$rendered"
grep -q '^kind: PersistentVolumeClaim$' "$rendered"
grep -q '^  name: api$' "$rendered"
grep -q 'example.invalid/revops-api:example@sha256:' "$rendered"
grep -q 'example.invalid/revops-web:example@sha256:' "$rendered"
grep -q 'ConnectionStrings__RevOps' "$chart_dir/README.md"

if grep -Eq '^kind: (Secret|StatefulSet)$' "$rendered"; then
  echo 'RevOps must use an existing Secret and external RDS MySQL.' >&2
  exit 1
fi

if helm template revops "$chart_dir" -f "$chart_dir/values-render.yaml" \
  --set api.replicaCount=2 > /dev/null 2>&1; then
  echo 'API multi-replica key-ring guard did not reject an unsafe render.' >&2
  exit 1
fi

if helm template revops "$chart_dir" -f "$chart_dir/values-render.yaml" \
  --set api.env.ConnectionStrings__RevOps=unsafe > /dev/null 2>&1; then
  echo 'Database credential guard did not reject an unsafe render.' >&2
  exit 1
fi

helm template revops "$chart_dir" --namespace revops \
  -f "$chart_dir/values-rancher.yaml" --set deployment.enabled=true \
  --set-string api.image.digest=sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa \
  --set-string web.image.digest=sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb > "$rendered"
grep -q 'ingressClassName: "traefik"' "$rendered"
grep -q 'storageClassName: "longhorn"' "$rendered"
grep -q 'harbor.dinecodetalkers.com/revops/api@sha256:' "$rendered"
grep -q 'harbor.dinecodetalkers.com/revops/web@sha256:' "$rendered"
grep -q 'name: harbor-revops-pull' "$rendered"
grep -A1 'name: CaptureIntelligence__Enabled' "$rendered" | grep -q 'value: "false"'
grep -A1 'name: StackAI__Enabled' "$rendered" | grep -q 'value: "false"'
if grep -q 'containerPort: 8443' "$rendered"; then
  echo 'Rancher must opt in to the TLS listener.' >&2
  exit 1
fi

helm template revops "$chart_dir" --namespace revops-dev \
  -f "$chart_dir/values-render.yaml" --set ingress.enabled=false \
  --set web.tls.existingSecret=revops-web-tls > "$rendered"
grep -q 'listen 8443 ssl;' "$rendered"
grep -q 'containerPort: 8443' "$rendered"
grep -q 'secretName: "revops-web-tls"' "$rendered"
grep -q 'scheme: HTTPS' "$rendered"
grep -q 'targetPort: https' "$rendered"
echo 'RevOps chart validation passed.'
