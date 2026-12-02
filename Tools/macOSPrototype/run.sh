#!/bin/bash
set -euo pipefail

exec "$(dirname "$0")/../macOS/run.sh" "$@"
