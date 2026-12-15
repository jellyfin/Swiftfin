#!/usr/bin/env bash
# Summarizes the requests that reached Jellyfin through the client certificate port 8920 (dev only, see README.md).
# Every request in logs/8920.log passed the mTLS check, so this shows which parts of the app used the certificate.
# Usage: check-log.sh [--clear]   (--clear empties the log, for example before a test run)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
LOG="$HERE/logs/8920.log"

if [ "${1:-}" = "--clear" ]; then
	mkdir -p "$HERE/logs" && : > "$LOG"
	echo "Cleared $LOG"
	exit 0
fi

[ -s "$LOG" ] || { echo "No requests in $LOG yet" >&2; exit 1; }

PYTHON="$(command -v python3.13 || command -v python3)"
"$PYTHON" -I - "$LOG" <<'PY'
import json, re, sys
from collections import Counter, defaultdict

kinds = [
    ("Posters and images", re.compile(r"/Items/[^/]+/Images/")),
    ("Trickplay", re.compile(r"/Videos/[^/]+/Trickplay/")),
    ("Subtitles", re.compile(r"/Subtitles/|\.vtt$|/subtitles\.m3u8")),
    ("Video, HLS", re.compile(r"/(Videos|videos)/[^/]+/(master|main|live)\.m3u8|/hls1?/")),
    ("Video, direct", re.compile(r"/(Videos|videos)/[^/]+/stream")),
    ("Websocket", re.compile(r"^/socket")),
    ("Other API", re.compile(r".")),
]

def client(agent):
    if re.search(r"Lavf|libmpv|mpv", agent):
        return "mpv"
    if re.search(r"AppleCoreMedia|AVPlayer", agent):
        return "AVPlayer"
    if "CFNetwork" in agent or "Swiftfin" in agent:
        return "app"
    return agent.split("/")[0] or "unknown"

rows = defaultdict(Counter)
clients = defaultdict(Counter)
certificates = Counter()

for line in open(sys.argv[1]):
    try:
        entry = json.loads(line)
    except ValueError:
        continue
    request = entry.get("request", {})
    uri = request.get("uri", "")
    path = uri.split("?")[0]
    kind = next(name for name, pattern in kinds if pattern.search(path))
    agent = (request.get("headers", {}).get("User-Agent") or [""])[0]
    rows[kind][entry.get("status", 0)] += 1
    clients[kind][client(agent)] += 1
    certificates[request.get("tls", {}).get("client_common_name", "none")] += 1

print("Requests through port 8920 (client certificate required):\n")
for name, _ in kinds:
    if name not in rows:
        print(f"  {name:20} none")
        continue
    statuses = ", ".join(f"{status}: {count}" for status, count in sorted(rows[name].items()))
    who = ", ".join(f"{who} {count}" for who, count in clients[name].most_common())
    print(f"  {name:20} {statuses:30} from {who}")

print("\nClient certificates:", ", ".join(f"{name} ({count})" for name, count in certificates.most_common()))
PY
