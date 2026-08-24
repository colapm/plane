#!/usr/bin/env bash
# Write Playwright storage state for the seeded development user.
#
# Declared as the `cookie-file` auth command of the `proxy` service in
# .niteshift/services.yaml, so the Niteshift preview opens already signed in.
# Plane authenticates with plain Django session cookies, which means signing in
# with curl and translating the cookie jar is enough — no browser needed.
#
# Cookies stay scoped to the application origin (http://localhost:4000, the
# Caddy proxy); Niteshift re-scopes them for the public preview host itself.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
APP_URL="${PLANE_APP_URL:-http://localhost:4000}"
STATE_FILE="${NITESHIFT_AUTH_STATE_FILE:?NITESHIFT_AUTH_STATE_FILE is not set}"

# shellcheck source=/dev/null
. "$REPO_ROOT/.niteshift/files/dev-user.env"

jar="$(mktemp)"
trap 'rm -f "$jar"' EXIT

csrf_token() {
  curl -sf -c "$jar" -b "$jar" "$APP_URL/auth/get-csrf-token/" >/dev/null
  awk '$6 == "csrftoken" { print $7 }' "$jar"
}

sign_in() {
  local path=$1 csrf=$2
  curl -sS -b "$jar" -c "$jar" -o /dev/null \
    -X POST "$APP_URL$path" \
    -H "Origin: $APP_URL" \
    -H "Referer: $APP_URL/" \
    --data-urlencode "csrfmiddlewaretoken=$csrf" \
    --data-urlencode "email=$PLANE_DEV_EMAIL" \
    --data-urlencode "password=$PLANE_DEV_PASSWORD"
}

# The app session and the /god-mode session are separate cookies.
sign_in /auth/sign-in/ "$(csrf_token)"
sign_in /api/instances/admins/sign-in/ "$(csrf_token)"

if ! curl -sf -b "$jar" "$APP_URL/api/users/me/" >/dev/null; then
  echo "signing in as $PLANE_DEV_EMAIL did not produce a usable session" >&2
  exit 1
fi

APP_URL="$APP_URL" JAR="$jar" STATE_FILE="$STATE_FILE" python3 - <<'PYTHON_EOF'
import json
import os
from urllib.parse import urlsplit

host = urlsplit(os.environ["APP_URL"]).hostname or "localhost"
cookies = []

# Netscape cookie jar columns: domain, include_subdomains, path, secure,
# expiry, name, value. curl flags HttpOnly cookies with a "#HttpOnly_" prefix
# on the domain column.
with open(os.environ["JAR"], encoding="utf-8") as fh:
    for line in fh:
        line = line.rstrip("\n")
        http_only = line.startswith("#HttpOnly_")
        if http_only:
            line = line[len("#HttpOnly_") :]
        elif line.startswith("#") or not line.strip():
            continue
        fields = line.split("\t")
        if len(fields) != 7:
            continue
        domain, _include_subdomains, path, secure, expires, name, value = fields
        if domain.lstrip(".") != host:
            continue
        cookies.append(
            {
                "name": name,
                "value": value,
                "domain": domain,
                "path": path or "/",
                "expires": float(expires) if expires != "0" else -1,
                "httpOnly": http_only,
                "secure": secure.upper() == "TRUE",
                "sameSite": "Lax",
            }
        )

if not cookies:
    raise SystemExit(f"no cookies scoped to {host} were captured")

with open(os.environ["STATE_FILE"], "w", encoding="utf-8") as fh:
    json.dump({"cookies": cookies, "origins": []}, fh, indent=2)

print(f"wrote {len(cookies)} cookies for {host} to {os.environ['STATE_FILE']}")
PYTHON_EOF
