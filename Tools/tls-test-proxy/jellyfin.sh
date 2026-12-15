#!/usr/bin/env bash
# Starts a throwaway Jellyfin server in Docker on localhost:8096, for the mTLS test proxy (dev only, see README.md).
# The library is ./media (test videos made by media.sh). Server data is kept in ./jellyfin.
# setup.sh then creates the user test (password jellyfin), the Movies library and trickplay images.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

[ -d media/Movies ] || ./media.sh
mkdir -p jellyfin/config jellyfin/cache

docker rm -f jellyfin-tls-test >/dev/null 2>&1 || true
docker run -d --name jellyfin-tls-test \
	-p 8096:8096 \
	-v "$HERE/jellyfin/config:/config" \
	-v "$HERE/jellyfin/cache:/cache" \
	-v "$HERE/media:/media:ro" \
	"${JELLYFIN_IMAGE:-jellyfin/jellyfin:latest}"

./setup.sh
