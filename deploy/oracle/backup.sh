#!/bin/bash
# Daily database backup for the Oracle deployment. Writes a compressed
# pg_dump to ~/avenelle-backups (mode 700) and keeps the newest $KEEP.
# A dump is only useful together with deploy/oracle/secrets/keys: provider
# keys and memories in it are encrypted with those keys.
set -euo pipefail
cd "$(dirname "$0")"
DEST="${AVENELLE_BACKUP_DIR:-$HOME/avenelle-backups}"
KEEP="${KEEP:-7}"
umask 077
mkdir -p "$DEST"
chmod 700 "$DEST"
stamp=$(date -u +%Y%m%dT%H%M%SZ)
tmp="$DEST/.avenelle-$stamp.dump.partial"
trap 'rm -f "$tmp"' EXIT
# </dev/null: without it, exec reads this script's stdin, and when the script
# is piped into bash (bash <<EOF) it swallows the commands that follow.
docker compose exec -T db pg_dump -U avenelle_admin -d avenelle -Fc </dev/null > "$tmp"
# A custom-format dump starts with PGDMP; anything else is an error page.
[ "$(head -c5 "$tmp")" = PGDMP ] || { echo "backup failed: not a pg_dump file" >&2; exit 1; }
mv "$tmp" "$DEST/avenelle-$stamp.dump"
ls -1t "$DEST"/avenelle-*.dump | tail -n +"$((KEEP + 1))" | xargs -r rm -f
echo "Backed up to $DEST/avenelle-$stamp.dump ($(du -h "$DEST/avenelle-$stamp.dump" | cut -f1)); keeping $KEEP."
