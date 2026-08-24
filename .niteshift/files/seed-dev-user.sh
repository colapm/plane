#!/usr/bin/env bash
# Seed the development user through Plane's own instance-admin sign-up endpoint.
#
# The endpoint creates the first User, marks the instance as set up (without
# which /auth/sign-in/ answers INSTANCE_NOT_CONFIGURED) and registers the user
# as an instance admin, so the same credentials work for the app and for
# /god-mode. Re-running it is a no-op: Plane answers ADMIN_ALREADY_EXIST (5150)
# or ADMIN_USER_ALREADY_EXIST (5180) once the user is there.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
API_URL="${PLANE_API_URL:-http://localhost:8000}"

# shellcheck source=/dev/null
. "$REPO_ROOT/.niteshift/files/dev-user.env"

jar="$(mktemp)"
trap 'rm -f "$jar"' EXIT

curl -sf -c "$jar" "$API_URL/auth/get-csrf-token/" >/dev/null
csrf="$(awk '$6 == "csrftoken" { print $7 }' "$jar")"
if [ -z "$csrf" ]; then
  echo "could not obtain a CSRF token from $API_URL" >&2
  exit 1
fi

redirect="$(
  curl -sS -b "$jar" -c "$jar" -o /dev/null -w '%{redirect_url}' \
    -X POST "$API_URL/api/instances/admins/sign-up/" \
    -H "Origin: $API_URL" \
    -H "Referer: $API_URL/" \
    --data-urlencode "csrfmiddlewaretoken=$csrf" \
    --data-urlencode "email=$PLANE_DEV_EMAIL" \
    --data-urlencode "password=$PLANE_DEV_PASSWORD" \
    --data-urlencode "first_name=$PLANE_DEV_FIRST_NAME" \
    --data-urlencode "last_name=$PLANE_DEV_LAST_NAME" \
    --data-urlencode "company_name=$PLANE_DEV_COMPANY" \
    --data-urlencode "is_telemetry_enabled=False"
)"

case "$redirect" in
  *error_code=5150* | *error_code=5180*)
    echo "development user $PLANE_DEV_EMAIL already exists"
    ;;
  *error_code=*)
    echo "instance admin sign-up failed: $redirect" >&2
    exit 1
    ;;
  *)
    echo "created development user $PLANE_DEV_EMAIL"
    ;;
esac
