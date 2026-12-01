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
cp -r "$HERE/project" "$W/project"; cd "$W/project"
printf '[project]\nname = "apptest"\n\n[packages]\npgstore = { git = "%s", rev = "%s" }\n\n[store]\nplugin = "pgstore"\n\n[store.pgstore]\ntls = "off"\n' \
  "$GIT" "$REV" > jac.toml
"$NEOJAC" install
mv eco "$W/eco-first"
"$NEOJAC" install --frozen
grep -E '^(commit|git|rev) ' jac.lock
"$NEOJAC" check
for app in appnative apppython; do
  "$NEOJAC" build $app > "$W/build.log" 2>&1 || { head -40 "$W/build.log"; exit 1; }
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

begin() { # app, its program, its variables' prefix, schema, instance, port: starts it, and says its process in STARTED
  env "JAC_$3_DATA=$W/data-$1-$5" "JAC_$3_LISTEN=127.0.0.1:$6" "JAC_STORE_SCHEMA=$4" \
    DATABASE_URL="postgresql://app:$PW@127.0.0.1:$PORT/app" "$2" >> "$W/$1-$5.log" 2>&1 < /dev/null &
  STARTED=$!
  for _ in $(seq 100); do
    if grep -q "listening on" "$W/$1-$5.log"; then return 0; fi
    if ! kill -0 "$STARTED" 2>/dev/null; then break; fi
    sleep 0.2
  done
  echo "FAILED: $1 did not start"; tail -5 "$W/$1-$5.log" | sed "s/$PW/[password]/g"; return 1
}
for pair in "appnative nat" "apppython py"; do
  app=${pair% *}; space=${pair#* }; prefix=$(echo "$app" | tr '[:lower:]' '[:upper:]')
  program=$(ls -d "$W"/project/dist/"$app"*); if [ -d "$program" ]; then program=$program/$app; fi
  mkdir "$W/$app-calls"
  for step in write read; do
    echo "== $app: $step$([ $step = read ] && echo ', after both were restarted')"
    : > "$W/$app-one.log"; : > "$W/$app-two.log"
    begin "$app" "$program" "$prefix" "$app" one $((PORT + 1)); ONE=$STARTED
    begin "$app" "$program" "$prefix" "$app" two $((PORT + 2)); TWO=$STARTED
    (cd "$W/$app-calls" && python3 -I "$HERE/calls.py" $step "$space" $((PORT + 1)) $((PORT + 2)))
    halt
  done
  if grep -qF "$PW" "$W/$app"-*.log; then echo "FAILED: a log shows the password"; exit 1; fi
done
echo "all passed; $("$PGBIN/postgres" --version); $("$NEOJAC" --version)"
