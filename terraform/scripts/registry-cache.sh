#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# registry-cache.sh – pull-through image caches for the kind cluster
#
# Every new kind cluster starts with an empty image store, so a rebuild used to
# download ~3 GB again (Argo CD alone: 221 MB in 8 min on the lab connection,
# which exceeded the Helm hook timeout). These caches keep the layers in Docker
# volumes on the host, so they survive "terraform destroy" of the cluster.
#
# Usage:  ./terraform/scripts/registry-cache.sh          # start (idempotent)
#         ./terraform/scripts/registry-cache.sh stop     # stop, keep the cache
#         ./terraform/scripts/registry-cache.sh purge    # stop and delete the cache
#
# Public images only: ghcr.io is cached anonymously, so private GHCR images are
# still pulled directly with the cluster's imagePullSecret.
# -----------------------------------------------------------------------------
set -euo pipefail

IMAGE="registry:2"
NETWORK="kind"
declare -A CACHES=(
  [kind-cache-docker]="https://registry-1.docker.io"
  [kind-cache-quay]="https://quay.io"
  [kind-cache-k8s]="https://registry.k8s.io"
  [kind-cache-ghcr]="https://ghcr.io"
  [kind-cache-ecr]="https://public.ecr.aws"
)

action="${1:-start}"

case "$action" in
  start)
    docker network inspect "$NETWORK" >/dev/null 2>&1 || docker network create "$NETWORK" >/dev/null
    for name in "${!CACHES[@]}"; do
      if docker ps -a --format '{{.Names}}' | grep -qx "$name"; then
        docker start "$name" >/dev/null
      else
        docker run -d --restart=always --name "$name" --network "$NETWORK" \
          -e REGISTRY_PROXY_REMOTEURL="${CACHES[$name]}" \
          -v "$name:/var/lib/registry" "$IMAGE" >/dev/null
      fi
      echo "✓ $name -> ${CACHES[$name]}"
    done
    ;;
  stop)
    docker stop "${!CACHES[@]}" >/dev/null 2>&1 || true
    echo "caches stopped (data kept)"
    ;;
  purge)
    docker rm -f "${!CACHES[@]}" >/dev/null 2>&1 || true
    docker volume rm "${!CACHES[@]}" >/dev/null 2>&1 || true
    echo "caches and their data removed"
    ;;
  *)
    echo "usage: $0 [start|stop|purge]" >&2
    exit 1
    ;;
esac
