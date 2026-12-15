#!/usr/bin/env bash
# Waits until nginx serves the app at PYTEST_API_BASE_URL (default
# http://localhost), or fails after about
# three minutes with the container status and recent logs. Used by CI.
set -euo pipefail

cd "$(dirname "$0")/../.."

base_url="${PYTEST_API_BASE_URL:-http://localhost}"
echo "Waiting for ${base_url} to return 200..."
for _ in $(seq 1 90); do
  if [ "$(curl -s -o /dev/null -w '%{http_code}' "${base_url}/api/auth/setup/status")" = "200" ]; then
    echo "Stack is ready."
    exit 0
  fi
  sleep 2
done

echo "Stack did not become ready in time." >&2
docker compose ps >&2
docker compose logs --no-color --tail 100 >&2
exit 1
