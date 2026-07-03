#!/usr/bin/env bash
# Launch the architecture diagram viewer. Usage: ./diagram-viewer/serve.sh [PORT]
exec python3 "$(dirname "$0")/serve.py" "$@"
