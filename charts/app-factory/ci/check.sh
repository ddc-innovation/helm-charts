#!/usr/bin/env bash
set -euo pipefail

chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
digest='sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
rendered="$(mktemp)"
cleanup() {
  rm -f "$rendered"
}
trap cleanup EXIT

settings=(
  --set-string "api.image.digest=$digest"
  --set-string "worker.image.digest=$digest"
  --set-string "redis.image.digest=$digest"
  --set-string 'config.TESTOPS_ENDPOINT=dns:///testops-api.testops.svc.cluster.local:50051'
)

helm lint "$chart_dir" "${settings[@]}"
helm template app-factory "$chart_dir" --namespace app-factory "${settings[@]}" > "$rendered"

grep -q 'kind: Deployment' "$rendered"
grep -q 'kind: StatefulSet' "$rendered"
grep -q 'kind: Ingress' "$rendered"
grep -q 'harbor.dinecodetalkers.com/app-factory/api@sha256:' "$rendered"
grep -q 'harbor.dinecodetalkers.com/app-factory/worker@sha256:' "$rendered"
grep -q 'harbor.dinecodetalkers.com/app-factory/redis@sha256:' "$rendered"
grep -q 'RUN_MIGRATIONS: "false"' "$rendered"

if grep -q '^kind: Secret$' "$rendered"; then
  echo 'The chart must not create credentials.' >&2
  exit 1
fi
if grep -Eq 'pgvector/pgvector|kind:.*PostgreSQL|name:.*postgres' "$rendered"; then
  echo 'The chart must use centralized PostgreSQL and must not deploy an embedded database.' >&2
  exit 1
fi

echo 'App Factory chart validation passed.'
