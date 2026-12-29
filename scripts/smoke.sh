#!/usr/bin/env bash
# Exercise the actual production entrypoint and baked-in metadata before publishing.
set -euo pipefail
container=$(docker run -d -p 127.0.0.1:18080:8080 "$1")
trap 'docker logs "$container"; docker rm -f "$container" >/dev/null' EXIT

# Docker Desktop can accept the connection before Gunicorn is ready, then reset it.
curl -fsS --retry 10 --retry-all-errors --retry-delay 1 --max-time 3 \
  http://127.0.0.1:18080/health | jq -e --arg version "$2" '.status == "ok" and .version == $version'
curl -fsS --max-time 3 http://127.0.0.1:18080/ |
  jq -e --arg version "$2" --arg sha "$3" \
    '.version == $version and .commit == $sha and .message == "Hello, world!"'
