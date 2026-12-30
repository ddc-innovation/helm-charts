#!/usr/bin/env bash
set -euo pipefail

chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
digest='sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
rendered="$(mktemp)"
cleanup() { rm -f "$rendered"; }
trap cleanup EXIT

settings=(
  --set-string "api.image.digest=$digest"
  --set-string "worker.image.digest=$digest"
  --set-string "flower.image.digest=$digest"
  --set-string "redis.image.digest=$digest"
)

helm lint "$chart_dir" -f "$chart_dir/values-prod.yaml" "${settings[@]}"
helm template testops "$chart_dir" --namespace testops \
  -f "$chart_dir/values-prod.yaml" "${settings[@]}" > "$rendered"

grep -q 'name: testops-api' "$rendered"
grep -q 'name: grpc' "$rendered"
grep -q 'containerPort: 50051' "$rendered"
grep -q 'name: testops-worker' "$rendered"
grep -q 'name: testops-flower' "$rendered"
grep -q 'kind: StatefulSet' "$rendered"
grep -q 'name: testops-redis' "$rendered"
grep -q 'harbor.dinecodetalkers.com/agentic-testops/api@sha256:' "$rendered"
grep -q 'harbor.dinecodetalkers.com/agentic-testops/worker@sha256:' "$rendered"
grep -q 'harbor.dinecodetalkers.com/agentic-testops/flower@sha256:' "$rendered"
grep -q 'harbor.dinecodetalkers.com/agentic-testops/redis@sha256:' "$rendered"
grep -q 'POSTGRES_SERVER: "postgres.dinecodetalkers.com"' "$rendered"
grep -q 'REDIS_HOST: "testops-redis"' "$rendered"

# Release manifests show the version tag while retaining the verified digest.
tagged=(--set-string api.image.tag=v0.1.0 --set-string worker.image.tag=v0.1.0)
helm lint "$chart_dir" -f "$chart_dir/values-prod.yaml" "${settings[@]}" "${tagged[@]}"
helm template testops "$chart_dir" --namespace testops \
  -f "$chart_dir/values-prod.yaml" "${settings[@]}" "${tagged[@]}" > "$rendered"
grep -q 'agentic-testops/api:v0.1.0@sha256:' "$rendered"
grep -q 'agentic-testops/worker:v0.1.0@sha256:' "$rendered"
grep -q 'LLM_INCLUDE_TEMPERATURE: "false"' "$rendered"

if grep -q '^kind: Secret$' "$rendered"; then
  echo 'The chart must not create credentials.' >&2
  exit 1
fi
if grep -Eq 'pgvector/pgvector|kind:.*PostgreSQL' "$rendered"; then
  echo 'The chart must use centralized PostgreSQL.' >&2
  exit 1
fi
if helm template testops "$chart_dir" --namespace testops "${settings[@]}" \
  --set-string config.POSTGRES_SERVER=db >/dev/null 2>&1; then
  echo 'The chart accepted the Docker-only PostgreSQL alias.' >&2
  exit 1
fi

echo 'Agentic TestOps chart validation passed.'
