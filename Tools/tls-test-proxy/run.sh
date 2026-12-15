#!/usr/bin/env bash
# Starts the mTLS test proxy. Generates the certificates on the first run.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
[ -f certs/server.pem ] || ./generate.sh
export JELLYFIN_UPSTREAM="${JELLYFIN_UPSTREAM:-localhost:8096}"
echo "Proxying to http://$JELLYFIN_UPSTREAM"
exec caddy run --config Caddyfile --adapter caddyfile
