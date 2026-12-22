#!/bin/bash
# Creates deploy/oracle/secrets/ on the server: database passwords, the TLS
# certificate the API verifies, the API secrets and env files. Run once, from
# deploy/oracle, as a user with sudo. Nothing here is printed or committed.
set -euo pipefail
cd "$(dirname "$0")"
PUBLIC_URL="${1:?Usage: ./make-secrets.sh https://avenelle.example.com}"
case "$PUBLIC_URL" in https://*) ;; *) echo "The public URL must start with https://" >&2; exit 1 ;; esac
if [ -e secrets ]; then echo "secrets/ already exists; refusing to overwrite it." >&2; exit 1; fi

umask 077
mkdir -p secrets/tls secrets/keys
hex() { openssl rand -hex "$1"; }

for name in admin owner app; do hex 24 > "secrets/pg_${name}_password"; done
hex 32 > secrets/keys/provider.key
hex 32 > secrets/keys/memory.key

# A private CA for this deployment only, and a certificate for the "db" host.
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -days 3650 -subj "/CN=Avenelle database CA" \
  -keyout secrets/tls/ca.key -out secrets/tls/ca.crt 2>/dev/null
openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -subj "/CN=db" -keyout secrets/tls/server.key -out secrets/tls/server.csr 2>/dev/null
openssl x509 -req -in secrets/tls/server.csr -CA secrets/tls/ca.crt \
  -CAkey secrets/tls/ca.key -CAcreateserial -days 3650 \
  -extfile <(printf "subjectAltName=DNS:db\nextendedKeyUsage=serverAuth") \
  -out secrets/tls/server.crt 2>/dev/null
rm -f secrets/tls/server.csr secrets/tls/ca.srl

cat > secrets/migrate.env <<ENV
AVENELLE_ENV=production
AVENELLE_DATABASE_URL=postgresql+psycopg://avenelle_owner:$(cat secrets/pg_owner_password)@db:5432/avenelle
AVENELLE_DB_SSL_ROOT_CERT=/tls/ca.crt
ENV
cat > secrets/api.env <<ENV
AVENELLE_ENV=production
AVENELLE_DATABASE_URL=postgresql+psycopg://avenelle_app:$(cat secrets/pg_app_password)@db:5432/avenelle
AVENELLE_DB_SSL_ROOT_CERT=/tls/ca.crt
AVENELLE_RATE_LIMIT_SECRET=$(hex 32)
AVENELLE_PROVIDER_KEY_FILE=/keys/provider.key
AVENELLE_MEMORY_KEY_FILE=/keys/memory.key
AVENELLE_PUBLIC_API_URL=$PUBLIC_URL
ENV

# Containers read these as their own users: PostgreSQL (999) and the API (10001).
# CHOWN can be overridden, e.g. CHOWN="podman unshare chown" for rootless tests.
CHOWN="${CHOWN:-sudo chown}"
chmod 644 secrets/tls/ca.crt secrets/tls/server.crt
$CHOWN 999:999 secrets/tls/server.key secrets/pg_admin_password \
  secrets/pg_owner_password secrets/pg_app_password
$CHOWN -R 10001:10001 secrets/keys
echo "Created $(pwd)/secrets. Back it up somewhere private: losing the keys makes stored provider keys and memories unreadable."
