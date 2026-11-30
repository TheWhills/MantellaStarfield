#!/usr/bin/env bash
# =============================================================================
# rebuild_unityserver.sh - recreate UNITYServer inside the DwemerDistro WSL distro
#
# UNITYServer = StobeServer (Dwemer-Dynamics) with a systematic rename
# (stobe->unity, kenshi->starfield, StobeServer->UNITYServer), served by
# Apache on port 8087 from a PostgreSQL database named "unity", plus UNITY's
# own speech-to-text endpoint. Database/Apache/permission steps mirror how
# DwemerDistro's own installer (bin/ddistro_server) sets up StobeServer.
#
# Run from Windows PowerShell (as root inside WSL, no sudo needed):
#   wsl -d DwemerAI4Skyrim3 -u root -- bash /mnt/c/Users/<you>/Downloads/unity_server_rebuild/rebuild_unityserver.sh
#
# Options (environment variables):
#   STOBE_REF=<branch|tag|commit>  StobeServer version to base on
#                                  (default: the repo's production branch)
#   FORCE=1                        replace an existing /var/www/html/UNITYServer
#                                  (the old folder is kept as UNITYServer.bak-<time>)
#   RESET_DB=1                     drop and recreate the "unity" database
#                                  (a pg_dump backup is written first)
#
# Safe to re-run: existing database tables are kept unless RESET_DB=1.
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STOBE_REPO="${STOBE_REPO:-https://github.com/Dwemer-Dynamics/StobeServer.git}"
STOBE_REF="${STOBE_REF:-}"
DEST=/var/www/html/UNITYServer
DB=unity
ROLE=dwemer
PORT=8087
PGPORT="${DDISTRO_POSTGRES_PORT:-5432}"
APP_USER=dwemer
WEB_GROUP=www-data
STAMP="$(date +%Y%m%d-%H%M%S)"

step() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || fail "Run as root:  wsl -d DwemerAI4Skyrim3 -u root -- bash $0"
for f in stt.php stt-whisper.php; do
    [ -f "$HERE/$f" ] || fail "Missing $f next to this script ($HERE)."
done
for cmd in git perl psql php curl a2ensite; do
    command -v "$cmd" >/dev/null 2>&1 || fail "'$cmd' not found - is this the DwemerDistro WSL distro?"
done
if [ -e "$DEST" ] && [ "${FORCE:-0}" != 1 ]; then
    fail "$DEST already exists. Re-run with FORCE=1 to replace it (it will be backed up first)."
fi

# -----------------------------------------------------------------------------
step "Starting PostgreSQL and Apache"
service postgresql start >/dev/null 2>&1 || true
service apache2 start >/dev/null 2>&1 || true
pg_isready -q -p "$PGPORT" || fail "PostgreSQL is not accepting connections on port $PGPORT."

# -----------------------------------------------------------------------------
step "Fetching StobeServer (${STOBE_REF:-production branch})"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
if [ -z "$STOBE_REF" ]; then
    git clone -q --depth 1 "$STOBE_REPO" "$WORK/src" || fail "Could not clone $STOBE_REPO"
elif ! git clone -q --depth 1 --branch "$STOBE_REF" "$STOBE_REPO" "$WORK/src" 2>/dev/null; then
    # STOBE_REF is a commit hash, not a branch/tag: full clone and check it out.
    git clone -q "$STOBE_REPO" "$WORK/src" || fail "Could not clone $STOBE_REPO"
    git -C "$WORK/src" checkout -q "$STOBE_REF" || fail "No such StobeServer version: $STOBE_REF"
fi
BASE_COMMIT="$(git -C "$WORK/src" rev-parse HEAD)"
echo "    based on StobeServer commit $BASE_COMMIT"
rm -rf "$WORK/src/.git"

# -----------------------------------------------------------------------------
step "Renaming stobe -> unity, kenshi -> starfield (file contents)"
# Text files only (perl -T). The Player2 integration uses the quoted literal
# 'STOBE' as a placeholder game key that its own code checks for, so on lines
# that deal with Player2/API keys that literal is left untouched; everything
# else on those lines (function names etc.) is still renamed.
cd "$WORK/src"
renamed=0
while IFS= read -r -d '' f; do
    perl -e 'exit((-T $ARGV[0]) ? 0 : 1)' "$f" || continue
    grep -qiE 'stobe|kenshi' "$f" || continue
    perl -pi -e '
        my $protect = /player2|api_key|gamekey|game_key/i;
        s/(["\x27])STOBE\1/$1\x00KEEP\x00$1/g if $protect;
        s/StobeServer/UNITYServer/g;
        s/STOBE/UNITY/g;  s/Stobe/Unity/g;  s/stobe/unity/g;
        s/KENSHI/STARFIELD/g;  s/Kenshi/Starfield/g;  s/kenshi/starfield/g;
        s/\x00KEEP\x00/STOBE/g if $protect;
    ' "$f"
    renamed=$((renamed + 1))
done < <(find . -type f -print0)
echo "    updated $renamed files"

step "Renaming stobe/kenshi file and folder names"
while IFS= read -r -d '' p; do
    d="$(dirname "$p")"; b="$(basename "$p")"
    nb="$(printf '%s' "$b" | perl -pe 's/STOBE/UNITY/g; s/Stobe/Unity/g; s/stobe/unity/g; s/KENSHI/STARFIELD/g; s/Kenshi/Starfield/g; s/kenshi/starfield/g')"
    [ "$b" = "$nb" ] || mv "$p" "$d/$nb"
done < <(find . -depth \( -iname '*stobe*' -o -iname '*kenshi*' \) -print0)

leftover="$(grep -rIil 'stobe' . | wc -l || true)"
echo "    files still mentioning 'stobe' (expected: only the protected Player2 placeholders): $leftover"

step "Syntax-checking every PHP file after the rename"
bad=0
while IFS= read -r -d '' f; do
    php -l "$f" >/dev/null 2>&1 || { echo "    PHP syntax error: $f"; bad=$((bad + 1)); }
done < <(find . -name '*.php' -print0)
[ "$bad" -eq 0 ] || fail "$bad PHP files failed to parse after the rename - nothing was installed."
echo "    all PHP files parse"

# -----------------------------------------------------------------------------
step "Adding UNITY's speech-to-text endpoint (plain-text response, as the plugin expects)"
cp "$HERE/stt.php" ./stt.php
mkdir -p ./stt
cp "$HERE/stt-whisper.php" ./stt/stt-whisper.php

step "Fixing reply labels (NPC replies to the player were logged as talking to another NPC)"
bash "$HERE/fix_reply_labels.sh" "$PWD"
rm -f ./processor/chat.php.bak
# Keep the Starfield seed with the server so it lives in the repo too
# (voice IDs stay out: local_voice_ids.sql is never copied in).
[ -f "$HERE/unity_seed_starfield.sql" ] && cp "$HERE/unity_seed_starfield.sql" ./data/import/

cat >> .gitignore <<'EOF'

# --- UNITY local-only files (never commit) ---
conf/conf.php
log/
soundcache/*
!soundcache/.gitkeep
local_*.sql
*.local.sql
EOF

printf '%s\n' "UNITYServer rebuilt $(date -u +%Y-%m-%dT%H:%M:%SZ) from StobeServer $BASE_COMMIT" > UNITY_BASE.txt

# -----------------------------------------------------------------------------
step "Installing to $DEST"
if [ -e "$DEST" ]; then
    mv "$DEST" "$DEST.bak-$STAMP"
    echo "    previous install moved to $DEST.bak-$STAMP"
fi
mv "$WORK/src" "$DEST"
cd "$DEST"
if [ ! -f conf/conf.php ] && [ -f conf/conf.sample.php ]; then
    cp conf/conf.sample.php conf/conf.php
fi
mkdir -p log soundcache

# -----------------------------------------------------------------------------
step "Database '$DB'"
pgsu() { sudo -u postgres psql -p "$PGPORT" -X -v ON_ERROR_STOP=1 "$@"; }
pgapp() { PGPASSWORD=dwemer psql -h localhost -p "$PGPORT" -U "$ROLE" -d "$DB" -X -v ON_ERROR_STOP=1 "$@"; }

if [ "$(pgsu -d template1 -tAc "SELECT 1 FROM pg_roles WHERE rolname='$ROLE'")" != 1 ]; then
    echo "    creating role $ROLE"
    pgsu -d template1 -c "CREATE ROLE $ROLE LOGIN PASSWORD 'dwemer';" >/dev/null
fi

db_exists="$(pgsu -d template1 -tAc "SELECT 1 FROM pg_database WHERE datname='$DB'")"
if [ "$db_exists" = 1 ] && [ "${RESET_DB:-0}" = 1 ]; then
    backup="/root/unity_db_backup_$STAMP.sql"
    echo "    RESET_DB=1: backing up to $backup, then dropping"
    sudo -u postgres pg_dump -p "$PGPORT" "$DB" > "$backup"
    pgsu -d template1 -c "DROP DATABASE $DB;" >/dev/null
    db_exists=""
fi
if [ "$db_exists" != 1 ]; then
    echo "    creating database $DB (UTF8)"
    sudo -u postgres createdb -p "$PGPORT" --maintenance-db=template1 --owner="$ROLE" \
        --encoding=UTF8 --locale=C --template=template0 "$DB"
fi

if ! pgsu -d "$DB" -c "CREATE EXTENSION IF NOT EXISTS vector; ALTER DATABASE $DB OWNER TO $ROLE;" >/dev/null 2>&1; then
    for helper in /usr/local/bin/ensure_portable_pgvector /home/dwemer/dwemerdistro/bin/ensure_portable_pgvector; do
        [ -x "$helper" ] && { echo "    installing pgvector via $helper"; "$helper" >/dev/null; break; }
    done
    pgsu -d "$DB" -c "CREATE EXTENSION IF NOT EXISTS vector; ALTER DATABASE $DB OWNER TO $ROLE;" >/dev/null \
        || fail "The pgvector extension is unavailable. Install StobeServer once from the DwemerDistro launcher (it sets pgvector up), then re-run this script."
fi

if [ "$(pgapp -tAc "SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='general_settings'")" != 1 ]; then
    echo "    importing baseline schema"
    pgapp -q -f data/schema.sql >/dev/null
else
    echo "    existing tables kept (use RESET_DB=1 to start fresh)"
fi

echo "    applying database updates"
update_log="$(mktemp)"
# Same failure test DwemerDistro's installer uses for StobeServer.
if ! (cd "$DEST" && php debug/run_db_updates.php) >"$update_log" 2>&1 \
   || grep -qEi '\[error\]|Failed to apply patch|PHP Fatal error' "$update_log"; then
    tail -25 "$update_log"
    fail "Database updates reported errors (full log: $update_log)."
fi
tail -3 "$update_log" | sed 's/^/    /'

# -----------------------------------------------------------------------------
step "Apache site on port $PORT"
ports_conf=/etc/apache2/ports.conf
grep -Eq "^[[:space:]]*Listen[[:space:]]+(0\.0\.0\.0:)?$PORT([[:space:]]|\$)" "$ports_conf" \
    || echo "Listen 0.0.0.0:$PORT" >> "$ports_conf"

cat > /etc/apache2/sites-available/unity.conf <<EOF
<VirtualHost *:$PORT>
	ServerAdmin webmaster@localhost
	DocumentRoot /var/www/html
	Alias /UNITYServer /var/www/html/UNITYServer

	<Directory /var/www/html>
		Options -Indexes +FollowSymLinks
		AllowOverride All
		Require all granted
	</Directory>

	<Directory /var/www/html/UNITYServer>
		Options -Indexes +FollowSymLinks
		AllowOverride All
		Require all granted
	</Directory>

	<Directory /var/www/html/UNITYServer/soundcache>
		Options +Indexes +FollowSymLinks
		AllowOverride None
		Require all granted
	</Directory>

	<Directory /var/www/html/UNITYServer/ui/images>
		Options +Indexes +FollowSymLinks
		AllowOverride None
		Require all granted
	</Directory>

	ErrorLog \${APACHE_LOG_DIR}/unity_error.log
	CustomLog \${APACHE_LOG_DIR}/unity_access.log combined

	LimitRequestLine 65535
</VirtualHost>
EOF
a2ensite unity.conf >/dev/null 2>&1 || true
apache2ctl configtest >/dev/null 2>&1 || { apache2ctl configtest; fail "Apache config test failed."; }
service apache2 reload >/dev/null 2>&1 || service apache2 restart >/dev/null

# -----------------------------------------------------------------------------
step "Permissions"
chown -R "$APP_USER:$WEB_GROUP" "$DEST"
chmod -R ug+rwX,o-rwx "$DEST"
find "$DEST" -type d -exec chmod g+s {} + >/dev/null 2>&1 || true

# -----------------------------------------------------------------------------
step "Local git repository (push this to a PRIVATE GitHub repo)"
if [ ! -d "$DEST/.git" ]; then
    sudo -u "$APP_USER" git -C "$DEST" init -q -b main
    sudo -u "$APP_USER" git -C "$DEST" add -A
    sudo -u "$APP_USER" git -C "$DEST" -c user.name="UNITY rebuild" -c user.email="unity-rebuild@localhost" \
        commit -q -m "UNITYServer rebuilt from StobeServer $BASE_COMMIT"
    echo "    initial commit created"
fi

# -----------------------------------------------------------------------------
step "Health check"
sleep 1
health="$(curl -s --max-time 10 "http://localhost:$PORT/UNITYServer/health.php" || true)"
echo "    $health"
if printf '%s' "$health" | grep -q '"ok":true'; then
    echo
    echo "UNITYServer is up:  http://localhost:$PORT/UNITYServer/ui/config_hub.php"
    echo "Next: run the seed SQL (see README.md), then add your API keys in the admin UI."
else
    echo
    echo "Health check did not report ok. Check: tail -50 /var/log/apache2/unity_error.log"
    exit 1
fi
