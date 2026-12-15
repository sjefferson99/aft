#!/usr/bin/env bash
# Starts the compose.yml stack for CI from a clean state, then waits until
# nginx serves the app. Used by .github/workflows/tests.yml; not for local use,
# as it overwrites .env.
#
# Every run gets fresh random secrets and an empty database, so test results
# don't depend on data left behind by earlier runs.
set -euo pipefail

cd "$(dirname "$0")/../.."

if [ -z "${CI:-}" ]; then
  echo "This script overwrites .env and is only meant for CI." >&2
  exit 1
fi

secret() { openssl rand -hex 32; }

cat > .env <<EOF
MYSQL_ROOT_PASSWORD=$(secret)
MYSQL_DATABASE=aft_db
MYSQL_USER=aft_user
MYSQL_PASSWORD=$(secret)
FLASK_ENV=development
FLASK_DEBUG=0
SECRET_KEY=$(secret)
REDIS_URL=redis://redis:6379/0
HOST_POWER_CONTROL=false
ENABLE_SERVER_SIDE_SESSIONS=true
SESSION_COOKIE_SECURE=true
HEALTHCHECK_TOKEN=$(secret)
HEALTHCHECK_ALLOWED_SOURCE_IP=127.0.0.1
CORS_ALLOWED_ORIGINS=http://localhost,http://127.0.0.1,https://localhost,https://127.0.0.1
EMBED_ALLOWED_ORIGINS=
REJECT_SOCKETIO_CONNECTIONS=false
WEBAUTHN_RP_ID=localhost
WEBAUTHN_ORIGINS=http://localhost,https://localhost
EOF

# The server container runs as a non-root user, so the bind-mounted folders
# must exist and be writable before Docker creates them as root. The runner
# is thrown away after the job, so wide permissions are fine here.
mkdir -p backups host-control
chmod a+rwx backups host-control

docker compose up -d --build

echo "Waiting for http://localhost to return 200..."
for _ in $(seq 1 90); do
  if [ "$(curl -s -o /dev/null -w '%{http_code}' http://localhost/api/auth/setup/status)" = "200" ]; then
    echo "Stack is ready."
    exit 0
  fi
  sleep 2
done

echo "Stack did not become ready in time." >&2
docker compose ps >&2
docker compose logs --no-color --tail 100 >&2
exit 1
