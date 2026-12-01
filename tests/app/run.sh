#!/usr/bin/env bash
# Installs pgstore from git into a new project, builds its native and cpython apps, and runs two instances of each on
# one Postgres: what one writes the other sees, writes at once are kept or refused whole, and a restart keeps it all.
# Needs: NEOJAC, PGBIN (Postgres 17 or newer), WORK (a directory that does not exist yet), REV (a commit or a tag),
# python3 and openssl. GIT is where to install from: the public repository unless it is set.
# It uses PORT (55920) and the two ports after it, stops only what it started, and deletes nothing. WORK then holds this
# run's test passwords, readable by you alone: delete it when you are done.
set -eu
: "${NEOJAC:?}" "${PGBIN:?}" "${WORK:?}" "${REV:?}"
GIT=${GIT:-https://github.com/MusabMahmoodh/neojac-postgres}; PORT=${PORT:-55920}
HERE=$(cd "$(dirname "$0")" && pwd)
umask 077
mkdir "$WORK"; W=$(cd "$WORK" && pwd); D=$W/data; ONE=; TWO=
halt() {
  for p in $ONE $TWO; do kill "$p" 2>/dev/null || true; wait "$p" 2>/dev/null || true; done
  ONE=; TWO=
}
stop() {
  halt
  if [ -f "$D/postmaster.pid" ]; then "$PGBIN/pg_ctl" -D "$D" -m fast -w stop > /dev/null || true; fi
}
trap stop EXIT
for p in "$PORT" $((PORT + 1)) $((PORT + 2)); do
  if (exec 3<> "/dev/tcp/127.0.0.1/$p") 2>/dev/null; then echo "port $p is taken"; exit 1; fi
done
for host in native cpython; do
  echo "== $host: install, install --frozen, check, build"
  cp -r "$HERE/project" "$W/$host"; cd "$W/$host"
  sed "s/space web: native/space web: $host/" "$HERE/project/archwire.jac" > archwire.jac
  printf '[project]\nname = "apptest"\n\n[packages]\npgstore = { git = "%s", rev = "%s" }\n\n[store]\nplugin = "pgstore"\n\n[store.pgstore]\ntls = "off"\nconnect_seconds = 6\n' \
    "$GIT" "$REV" > jac.toml
  "$NEOJAC" install
  mv eco "$W/eco-first-$host"
  "$NEOJAC" install --frozen
  grep -E '^(commit|git|rev) ' jac.lock
  "$NEOJAC" check
  "$NEOJAC" build web > "$W/build.log" 2>&1 || { head -40 "$W/build.log"; exit 1; }
done
mkdir "$W/sock"
PW=$(openssl rand -hex 16); SUPER=$(openssl rand -hex 16); printf '%s' "$SUPER" > "$W/super"
"$PGBIN/initdb" -D "$D" -U super --pwfile="$W/super" -A scram-sha-256 -E UTF8 --locale=C > "$W/initdb.log"
printf "listen_addresses = '127.0.0.1'\nport = %s\nunix_socket_directories = '%s/sock'\n" "$PORT" "$W" >> "$D/postgresql.conf"
"$PGBIN/pg_ctl" -D "$D" -l "$W/server.log" -w start > /dev/null < /dev/null
PGPASSWORD=$SUPER "$PGBIN/psql" -qX -v ON_ERROR_STOP=1 -v pw="$PW" -h "$W/sock" -p "$PORT" -U super -d postgres <<'S'
create role app login password :'pw';
create database app owner app;
S

begin() { # host, its program, instance, port: starts it, and says its process in STARTED
  env "JAC_WEB_DATA=$W/data-$1-$3" "JAC_WEB_LISTEN=127.0.0.1:$4" "JAC_STORE_SCHEMA=app_$1" JAC_STORE_READ_SECONDS=20 \
    DATABASE_URL="postgresql://app:$PW@127.0.0.1:$PORT/app" "$2" >> "$W/$1-$3.log" 2>&1 < /dev/null &
  STARTED=$!
  for _ in $(seq 100); do
    if grep -q "listening on" "$W/$1-$3.log"; then return 0; fi
    if ! kill -0 "$STARTED" 2>/dev/null; then break; fi
    sleep 0.2
  done
  echo "FAILED: the $1 app did not start"; tail -5 "$W/$1-$3.log" | sed "s/$PW/[password]/g"; return 1
}
for host in native cpython; do
  program=$(ls -d "$W/$host"/dist/web*); if [ -d "$program" ]; then program=$program/web; fi
  mkdir "$W/calls-$host"
  for step in write read; do
    echo "== $host: $step$(if [ $step = read ]; then echo ', after both were restarted'; fi)"
    : > "$W/$host-one.log"; : > "$W/$host-two.log"
    begin "$host" "$program" one $((PORT + 1)); ONE=$STARTED
    begin "$host" "$program" two $((PORT + 2)); TWO=$STARTED
    (cd "$W/calls-$host" && python3 -I "$HERE/calls.py" $step web $((PORT + 1)) $((PORT + 2)))
    halt
    if grep -qF "$PW" "$W/$host"-*.log; then echo "FAILED: a log shows the password"; exit 1; fi
  done
done
echo "all passed; $("$PGBIN/postgres" --version); $("$NEOJAC" --version)"
