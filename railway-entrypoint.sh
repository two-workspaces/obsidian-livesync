#!/bin/bash
# Railway wrapper for the Obsidian LiveSync server (Apache CouchDB).
# On every boot it writes the CouchDB settings the Self-hosted LiveSync plugin
# needs from the service variables, starts CouchDB, creates the vault database,
# and prints the connection details (and a Setup URI) in the deploy logs.
# A bad variable or too little memory serves a page that says what to fix,
# instead of a crash loop.
set -u

NOTICE=/opt/railway/railway-notice.pl
ETC=/opt/couchdb/etc/local.d
CONF=$ETC/90-railway.ini
DATA=/opt/couchdb/data
log() { echo "[railway] $*"; }

# park MESSAGE: serve the notice page until the next deploy (the deploy stays healthy).
park() {
  log "$1"
  export RAILWAY_NOTICE="$1"
  exec perl "$NOTICE"
}

export PORT="${PORT:-5984}"
case "$PORT" in ''|*[!0-9]*) export PORT=5984; park "PORT must be a number; leave it at 5984." ;; esac

# --- variables -------------------------------------------------------------------------
user="${COUCHDB_USER:-}"
pass="${COUCHDB_PASSWORD:-}"
secret="${COUCHDB_SECRET:-}"
db="${COUCHDB_DATABASE-obsidiannotes}"
origins="${CORS_ORIGINS:-app://obsidian.md,capacitor://localhost,http://localhost}"
origins="${origins// /}"
url="${LIVESYNC_URL:-}"
url="${url%/}"
e2e="${LIVESYNC_PASSPHRASE:-}"
uripass="${SETUP_URI_PASSPHRASE:-}"

[[ "$user" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] ||
  park "COUCHDB_USER must be 1 to 64 letters, digits, dots, dashes or underscores, starting with a letter or digit (it is set to: '$user')."
[ "${#pass}" -ge 12 ] ||
  park "COUCHDB_PASSWORD must be at least 12 characters (it has ${#pass}). The template generates one; restore it, or set a longer one and redeploy."
[[ "$pass" =~ ^[[:graph:]]+$ ]] ||
  park "COUCHDB_PASSWORD must not contain spaces, line breaks or other invisible characters."
[ "$pass" != "$user" ] || park "COUCHDB_PASSWORD must not be the same as COUCHDB_USER."
[[ "$secret" =~ ^[A-Za-z0-9._-]{16,}$ ]] ||
  park "COUCHDB_SECRET must be at least 16 letters, digits, dots, dashes or underscores. The template generates one; restore it, or set a new random value (changing it signs out cookie sessions)."
if [ -n "$db" ]; then
  [[ "$db" =~ ^[a-z][a-z0-9_\$\(\)+-]*$ ]] ||
    park "COUCHDB_DATABASE must start with a lower-case letter and use only a-z, 0-9 and _ \$ ( ) + - (it is set to: '$db'). Leave it empty to create no database."
fi
if [ -n "$url" ]; then
  [[ "$url" =~ ^https?://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] ||
    park "LIVESYNC_URL must be the address devices use, such as https://your-domain.up.railway.app, without a path (it is set to: '$url')."
fi
IFS=, read -r -a olist <<< "$origins"
for o in "${olist[@]}"; do
  [[ "$o" =~ ^[a-z][a-z0-9+.-]*://[^/,\;]+$ ]] ||
    park "CORS_ORIGINS must be a comma-separated list of origins such as app://obsidian.md (no '*', no paths). '$o' is not one."
done

# --- memory ----------------------------------------------------------------------------
MIN_MB="${COUCHDB_MIN_MEMORY_MB:-192}"
if [ -r /sys/fs/cgroup/memory.max ]; then
  max=$(cat /sys/fs/cgroup/memory.max)
  if [ "$max" != "max" ] && [ "$max" -lt $((MIN_MB * 1024 * 1024)) ] 2>/dev/null; then
    park "This service has $((max / 1024 / 1024)) MB of memory; CouchDB needs at least ${MIN_MB} MB. Raise the service's memory limit in Settings > Resources and redeploy."
  fi
fi

# --- volume ----------------------------------------------------------------------------
mkdir -p "$DATA" 2>/dev/null && touch "$DATA/.railway-write-test" 2>/dev/null && rm -f "$DATA/.railway-write-test" ||
  park "Cannot write to $DATA. Attach a volume at /opt/couchdb/data (the template does)."
if command -v mountpoint >/dev/null && ! mountpoint -q "$DATA"; then
  log "WARNING: $DATA is not a volume: the vault data is lost on the next deploy. Attach a volume at $DATA."
fi
# The server's uuid stays fixed for the life of the volume.
if [ ! -s "$DATA/.railway-uuid" ]; then
  od -An -tx1 -N16 /dev/urandom | tr -d ' \n' > "$DATA/.railway-uuid"
fi
uuid=$(tr -cd 'a-f0-9' < "$DATA/.railway-uuid")

# --- admin password hash, kept on the volume ----------------------------------------------
# Given a plain-text admin password, CouchDB hashes it with a new salt on every boot, and
# that signs out every cookie session (Fauxton). So hash it here, the way CouchDB does
# (PBKDF2-SHA256, 600000 iterations), and reuse the hash while the password is unchanged.
pbkdf2() {
  openssl kdf -keylen 32 -kdfopt digest:SHA256 -kdfopt "pass:$1" -kdfopt "salt:$2" -kdfopt iter:600000 PBKDF2 2>/dev/null |
    tr -d ':\n' | tr 'A-F' 'a-f'
}
hashfile="$DATA/.railway-admin-hash"
admin=""
if [ -s "$hashfile" ] && read -r huser hval < "$hashfile" && [ "$huser" = "$user" ]; then
  hkey=${hval#-pbkdf2:sha256-}; hkey=${hkey%%,*}
  hsalt=${hval#*,}; hsalt=${hsalt%%,*}
  [ -n "$hkey" ] && [ "$(pbkdf2 "$pass" "$hsalt")" = "$hkey" ] && admin="$hval"
fi
if [ -z "$admin" ]; then
  hsalt=$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')
  hkey=$(pbkdf2 "$pass" "$hsalt")
  if [[ "$hkey" =~ ^[0-9a-f]{64}$ ]]; then
    admin="-pbkdf2:sha256-$hkey,$hsalt,600000"
    printf '%s %s\n' "$user" "$admin" > "$hashfile"
  else
    log "could not hash the admin password with openssl; CouchDB hashes it itself (cookie sessions end at each restart)"
    admin="$pass"
  fi
fi

# --- CouchDB settings, rewritten on every boot ------------------------------------------
# These are the settings the plugin's own "Check server requirements" asks for
# (upstream utils/couchdb/provision.ts and docker/config/livesync.ini).
# Settings changed later in Fauxton land in docker.ini; it is emptied on each boot so
# the variables stay the source of truth.
: > "$ETC/docker.ini"
umask 077
cat > "$CONF" <<EOF
; Written by railway-entrypoint.sh on every boot. Edit the service variables instead.
[couchdb]
uuid = $uuid
single_node = true
max_document_size = 50000000

[cluster]
; one node: keep one copy of each shard (the default 3 logs errors on a single node)
n = 1

[chttpd]
port = $PORT
bind_address = ::
require_valid_user = true
; /_up stays open without a login so Railway's healthcheck passes; it says only "ok".
require_valid_user_except_for_up = true
max_http_request_size = 4294967296
enable_cors = true

[chttpd_auth]
secret = $secret
require_valid_user = true

[httpd]
WWW-Authenticate = Basic realm="couchdb"
enable_cors = true

[cors]
credentials = true
origins = $origins

[log]
level = ${COUCHDB_LOG_LEVEL:-warning}

[admins]
$user = $admin
EOF
umask 022

# --- Erlang schedulers -------------------------------------------------------------------
# Erlang starts one scheduler per host CPU (48 on Railway), each with its own memory
# pools: ~110 MB of overhead at rest. Size them to the service's vCPUs instead, at most 4,
# which is plenty for syncing vaults. Set ERL_FLAGS yourself to override.
if [ -z "${ERL_FLAGS:-}" ]; then
  cpus=$(nproc 2>/dev/null || echo 2)
  if [ -r /sys/fs/cgroup/cpu.max ] && read -r quota period < /sys/fs/cgroup/cpu.max && [ "$quota" != max ]; then
    cpus=$(( (quota + period - 1) / period ))
  fi
  [ "$cpus" -gt 4 ] 2>/dev/null && cpus=4
  [ "$cpus" -ge 1 ] 2>/dev/null || cpus=1
  export ERL_FLAGS="+S $cpus:$cpus +SDcpu $cpus:$cpus"
fi

# --- run CouchDB; on a crash show why, then try again ------------------------------------
child=""
trap '[ -n "$child" ] && kill -TERM "$child" 2>/dev/null; [ -n "$child" ] && wait "$child"; exit 0' TERM INT

up() { curl -fs -o /dev/null --max-time 3 "http://127.0.0.1:$PORT/_up"; }
api() { curl -sS --max-time 30 -u "$user:$pass" "$@"; }

setup_once() {
  local code
  # single_node creates _users and _replicator; make sure, so CouchDB never logs them missing.
  for sys in _users _replicator; do
    code=$(api -o /dev/null -w '%{http_code}' -X PUT "http://127.0.0.1:$PORT/$sys")
    case "$code" in 201|202|412) ;; *) log "could not create $sys (HTTP $code)" ;; esac
  done
  if [ -n "$db" ]; then
    code=$(api -o /dev/null -w '%{http_code}' -X PUT "http://127.0.0.1:$PORT/$db")
    case "$code" in
      201|202) log "created the vault database '$db'" ;;
      412) ;;
      *) log "could not create the database '$db' (HTTP $code)" ;;
    esac
  fi
  log "Ready. In Obsidian > Self-hosted LiveSync: URL ${url:-https://<the service domain>}  username $user  password (the COUCHDB_PASSWORD variable)  database ${db:-<none created>}"
  print_setup_uri
}

# A Setup URI for the plugin, made with CouchDB's own Erlang from the settings the
# plugin's generator produces (setup-uri.script; no JavaScript runtime in the image).
print_setup_uri() {
  local why=""
  [ -n "$url" ] || why="LIVESYNC_URL is empty"
  [ -n "$db" ] || why="COUCHDB_DATABASE is empty"
  [ "${#e2e}" -ge 8 ] || why="LIVESYNC_PASSPHRASE has fewer than 8 characters"
  [ "${#uripass}" -ge 8 ] || why="SETUP_URI_PASSPHRASE has fewer than 8 characters"
  if [ -n "$why" ]; then log "No Setup URI printed: $why. Enter the values above in the plugin by hand."; return; fi
  if [ ! -s "$DATA/.railway-id-key" ]; then
    od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > "$DATA/.railway-id-key"
  fi
  local erts crypto out
  local run='case file:script("/opt/railway/setup-uri.script") of {ok, _} -> halt(0); E -> io:format(standard_error, "~p~n", [E]), halt(1) end.'
  erts=$(ls -d /opt/couchdb/erts-* | head -n 1)
  crypto=$(ls -d /opt/couchdb/lib/crypto-*/ebin | head -n 1)
  out=$(env -i PATH=/usr/bin:/bin HOME=/tmp ROOTDIR=/opt/couchdb BINDIR="$erts/bin" EMU=beam PROGNAME=erl \
        SETUP_URI_TEMPLATE=/opt/railway/settings.template.json LIVESYNC_HOST="$url" \
        COUCHDB_USER="$user" COUCHDB_PASSWORD="$pass" COUCHDB_DATABASE="$db" \
        LIVESYNC_PASSPHRASE="$e2e" SETUP_URI_PASSPHRASE="$uripass" \
        LIVESYNC_ID_KEY="$(tr -cd 'a-f0-9' < "$DATA/.railway-id-key")" \
        timeout 60 "$erts/bin/erlexec" +S 1:1 +SDcpu 1:1 +SDio 1 -boot /opt/couchdb/releases/start_clean \
        -noshell -noinput -pa "$crypto" \
        -eval "$run" 2>&1)
  case "$out" in
    "obsidian://setuplivesync?settings="*)
      log "Setup URI for the first device (Obsidian > Self-hosted LiveSync > Use a Setup URI; its passphrase is the SETUP_URI_PASSPHRASE variable):"
      echo "$out" ;;
    *) log "Could not make a Setup URI ($out); enter the values above in the plugin by hand." ;;
  esac
}

tries=0
while :; do
  started=$(date +%s)
  env -u COUCHDB_USER -u COUCHDB_PASSWORD -u COUCHDB_SECRET -u LIVESYNC_PASSPHRASE -u SETUP_URI_PASSPHRASE \
    /docker-entrypoint.sh /opt/couchdb/bin/couchdb &
  child=$!
  for _ in $(seq 1 120); do
    up && break
    kill -0 "$child" 2>/dev/null || break
    sleep 1
  done
  if up; then setup_once; fi
  wait "$child"
  code=$?
  child=""
  [ $(( $(date +%s) - started )) -gt 600 ] && tries=0
  tries=$((tries + 1))
  pause=$((tries * 30)); [ "$pause" -gt 300 ] && pause=300
  log "CouchDB stopped with exit code $code (attempt $tries); showing the notice page and starting again in ${pause}s."
  if [ "$code" = 137 ]; then
    why="It was killed, most likely for running out of memory: raise the service's memory limit in Settings > Resources."
  else
    why="The reason is in this service's deploy logs just above this message."
  fi
  RAILWAY_NOTICE="CouchDB stopped with exit code $code (attempt $tries). $why It starts again by itself in ${pause} seconds." \
    perl "$NOTICE" &
  child=$!
  sleep "$pause" &
  wait $!
  kill "$child" 2>/dev/null; wait "$child" 2>/dev/null
  child=""
  sleep 1
done
