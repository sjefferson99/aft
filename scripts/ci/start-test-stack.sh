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
CORS_ALLOWED_ORIGINS=http://localhost,http://127.0.0.1,https://localhost,https://127.0.0.1,http://localhost:8080,https://localhost:8443
EMBED_ALLOWED_ORIGINS=
REJECT_SOCKETIO_CONNECTIONS=false
WEBAUTHN_RP_ID=localhost
WEBAUTHN_ORIGINS=http://localhost,https://localhost,http://localhost:8080,https://localhost:8443
EOF

# Ports 8080 and 8443 instead of 80 and 443: something on GitHub's runners
# sometimes holds 443 already, so nginx couldn't start. The workflow points
# the suites here with PYTEST_*_BASE_URL. compose.override.yml is
# gitignored, and compose loads it automatically.
cat > compose.override.yml <<'EOF'
services:
  nginx:
    ports: !override
      - "8080:80"
      - "8443:443"
EOF

# The server container runs as a non-root user, so the bind-mounted folders
# must exist and be writable before Docker creates them as root. The runner
# is thrown away after the job, so wide permissions are fine here.
mkdir -p backups host-control
chmod a+rwx backups host-control

docker compose up -d --build

scripts/ci/wait-for-stack.sh
