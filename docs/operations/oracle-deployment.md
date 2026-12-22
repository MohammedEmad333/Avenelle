# Deploying the API on the Oracle server

The API runs at `https://avenelle.edubridge.win` on the shared Oracle server (Ubuntu 24.04, arm64). Cloudflare proxies the hostname to Caddy, and Caddy forwards to the API on `127.0.0.1:8210`. [`deploy/oracle/compose.yaml`](../../deploy/oracle/compose.yaml) runs three services under the Compose project `avenelle`:

| Service | Role |
| --- | --- |
| `db` | PostgreSQL 17 with TLS, on an internal network with no route outside. Data lives in the `avenelle_db-data` volume. |
| `migrate` | Runs `alembic upgrade head` as the schema owner `avenelle_owner`, then grants the runtime role (`python -m avenelle.runtime_grants avenelle_app`). It exits when done. |
| `api` | Uvicorn as `avenelle_app`, with production settings, access logs off and forwarded headers trusted only from the Compose gateway `172.31.210.1`. |

Production verifies the database certificate. `make-secrets.sh` creates a private CA for this deployment and a certificate for the `db` host. Public registration is off in production; accounts are created with `python -m avenelle.create_account`.

## First deployment

1. **DNS.** In Cloudflare, add an `A` record `avenelle` → the server's public IP, proxied (orange cloud), like the other `edubridge.win` sites.
2. **Pick a free subnet.** The API's `edge` network defaults to `172.31.210.0/24`, which Docker refuses if any existing network or route contains it, for example `172.31.0.0/16` or `172.16.0.0/12`. List what is taken:

   ```bash
   docker network inspect $(docker network ls -q) --format '{{.Name}} {{range .IPAM.Config}}{{.Subnet}} {{end}}' | sort -k2 -V
   ip -4 route
   ```

   If the default overlaps, choose a free `/24` and set it, with its `.1` gateway, in `deploy/oracle/.env` (after cloning in the next step):

   ```bash
   printf 'AVENELLE_EDGE_SUBNET=10.210.0.0/24\nAVENELLE_EDGE_GATEWAY=10.210.0.1\n' > ~/Avenelle/deploy/oracle/.env
   ```

   The gateway is also the only address the API trusts for forwarded client addresses.

3. **Clone and create secrets.**

   ```bash
   git clone https://github.com/MohammedEmad333/Avenelle.git ~/Avenelle
   cd ~/Avenelle/deploy/oracle
   ./make-secrets.sh https://avenelle.edubridge.win
   ```

   Back up `~/Avenelle/deploy/oracle/secrets` privately. Losing `keys/` makes stored provider keys and memories unreadable.

4. **Start.**

   ```bash
   docker compose up -d --build
   docker compose ps
   curl -s http://127.0.0.1:8210/health/ready
   ```

   `migrate` shows `Exited (0)`, `api` and `db` show `healthy`, and the health check returns `{"status":"ready"}`.

5. **Caddy.** Back up the Caddyfile, append the site, validate and reload:

   ```bash
   cp ~/caddy/Caddyfile ~/caddy/Caddyfile.pre-avenelle-$(date -u +%Y%m%dT%H%M%SZ).bak
   cat >> ~/caddy/Caddyfile <<'CADDY'

   avenelle.edubridge.win {
   	import edubridge_security_headers
   	reverse_proxy 127.0.0.1:8210 {
   		# The real client, resolved through the trusted Cloudflare ranges.
   		header_up X-Forwarded-For {client_ip}
   	}
   }
   CADDY
   docker exec caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
   docker exec caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
   curl -s https://avenelle.edubridge.win/health/ready
   ```

   Replacing the header matters: by default Caddy appends the Cloudflare address, and the API would rate-limit by Cloudflare's address instead of the client's.

6. **Create the owner account.** The password is typed twice and never shown:

   ```bash
   docker compose exec api python -m avenelle.create_account you@example.com
   ```

7. **Build the app** for the public address:

   ```bash
   flutter build apk --release --dart-define=AVENELLE_API_URL=https://avenelle.edubridge.win \
     --dart-define=AVENELLE_OPEN_REGISTRATION=false
   ```

   `AVENELLE_OPEN_REGISTRATION=false` hides **Create account**, which the server refuses in production. Production also serves no `/docs`, `/redoc` or `/openapi.json`; the contract is `packages/contracts/openapi.json`.

8. **Schedule backups.** `backup.sh` writes a `pg_dump` to `~/avenelle-backups` (mode `700`) and keeps the newest 7. Run it once, then add it to cron at 03:30 server time:

   ```bash
   ~/Avenelle/deploy/oracle/backup.sh
   ( crontab -l 2>/dev/null | grep -v 'Avenelle/deploy/oracle/backup.sh'
     echo '30 3 * * * $HOME/Avenelle/deploy/oracle/backup.sh >> $HOME/avenelle-backups/backup.log 2>&1' ) | crontab -
   ```

   The dumps stay on the same server, so copy them off it now and then. A dump needs `secrets/keys` to read the encrypted provider keys and memories.

## Updates

```bash
cd ~/Avenelle && git pull --ff-only
cd deploy/oracle && docker compose up -d --build
```

`migrate` runs again before the API restarts. Run `./backup.sh` first for releases with migrations.

## Restore

```bash
cd ~/Avenelle/deploy/oracle
docker compose stop api
docker compose exec -T db sh -c 'dropdb -U avenelle_admin avenelle && createdb -U avenelle_admin -O avenelle_owner avenelle && psql -U avenelle_admin -d avenelle -c "REVOKE CREATE ON SCHEMA public FROM PUBLIC"'
docker compose exec -T db pg_restore -U avenelle_admin -d avenelle --no-owner --role=avenelle_owner < ~/avenelle-backups/avenelle-YYYYMMDDTHHMMSSZ.dump
docker compose up -d
```

`migrate` re-applies the runtime grants when the stack starts.

## Optional: Google billing check

Copy the OAuth client file into `secrets/keys/google-oauth` (owner `10001`, mode `600`), add `AVENELLE_GOOGLE_OAUTH_FILE=/keys/google-oauth` to `secrets/api.env`, add `https://avenelle.edubridge.win/v1/providers/gemini/billing/callback` as an authorized redirect URI in the Google Cloud console, then run `docker compose up -d`.
