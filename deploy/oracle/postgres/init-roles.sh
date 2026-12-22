#!/bin/bash
# First start only: the schema owner runs migrations, the API connects as the
# runtime role, which gets its grants from avenelle.runtime_grants.
set -euo pipefail
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -v owner="$(cat /run/secrets/pg_owner_password)" \
  -v app="$(cat /run/secrets/pg_app_password)" <<'SQL'
CREATE ROLE avenelle_owner LOGIN PASSWORD :'owner';
CREATE ROLE avenelle_app LOGIN PASSWORD :'app';
CREATE DATABASE avenelle OWNER avenelle_owner;
REVOKE ALL ON DATABASE avenelle FROM PUBLIC;
GRANT CONNECT ON DATABASE avenelle TO avenelle_app;
\connect avenelle
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
SQL
