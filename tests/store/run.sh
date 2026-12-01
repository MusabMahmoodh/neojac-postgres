#!/usr/bin/env bash
# The same calls on neojac's sqlite plugin and on pgstore, with a real Postgres of its own over TLS, as native and
# cpython apps: the replies must be the same.
# Needs: NEOJAC, PGBIN (Postgres 17 or newer), WORK (a directory that does not exist yet), openssl and python3.
# It uses PORT (55910), stops only the server it started, and deletes nothing. WORK then holds this run's test
# passwords and keys, readable by you alone: delete it when you are done.
set -eu
: "${NEOJAC:?}" "${PGBIN:?}" "${WORK:?}"
PORT=${PORT:-55910}; HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(cd "$HERE/../.." && pwd)
umask 077
mkdir "$WORK"; W=$(cd "$WORK" && pwd); D=$W/data
export NEOJAC_CACHE_DIR=${NEOJAC_CACHE_DIR:-$W/cache}
stop() { if [ -f "$D/postmaster.pid" ]; then "$PGBIN/pg_ctl" -D "$D" -m fast -w stop > /dev/null || true; fi; }
trap stop EXIT
if (exec 3<> "/dev/tcp/127.0.0.1/$PORT") 2>/dev/null; then echo "port $PORT is taken"; exit 1; fi

mkdir "$W/sock" "$W/hello" "$W/pgstorelib"
printf 'with entry {\n    print(1);\n}\n' > "$W/hello/main.jac"
(cd "$W/hello" && "$NEOJAC" check main.jac)
SHIPPED=
for d in "$NEOJAC_CACHE_DIR"/store/*/; do if [ -d "${d}abstractions/store/sqlite" ]; then SHIPPED=${d%/}; fi; done
if [ -z "$SHIPPED" ]; then echo "the release's own plugins were not found"; exit 1; fi
cp -r "$SHIPPED/abstractions/store/sqlite" "$W/sqlitelib"
cp -r "$REPO/client" "$REPO/impl" "$REPO/store.jac" "$REPO/archwire.jac" "$W/pgstorelib/"; cp -r "$HERE/probe" "$W/probe"
printf '[project]\nname = "pgstorelib"\nkind = "library"\n' > "$W/pgstorelib/jac.toml"
printf '[project]\nname = "sqlitelib"\nkind = "library"\n\n[packages]\nsqlfile = { path = "%s/libraries/sqlfile" }\n' \
  "$SHIPPED" > "$W/sqlitelib/jac.toml"
cd "$W/probe"
for s in nat py; do "$NEOJAC" check --space $s; done
"$NEOJAC" check
for app in storenative storepython; do
  "$NEOJAC" build $app > "$W/build.log" 2>&1 || { head -40 "$W/build.log"; exit 1; }
done
NATIVE=$(ls -d "$W"/probe/dist/storenative*); if [ -d "$NATIVE" ]; then NATIVE=$NATIVE/storenative; fi
PYTHON=$W/probe/dist/storepython/storepython

PW=$(openssl rand -hex 16); SUPER=$(openssl rand -hex 16); printf '%s' "$SUPER" > "$W/super"
"$PGBIN/initdb" -D "$D" -U super --pwfile="$W/super" -A scram-sha-256 -E UTF8 --locale=C > "$W/initdb.log"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=ca -keyout "$W/ca.key" -out "$W/ca.crt" \
  -addext keyUsage=critical,keyCertSign 2>/dev/null
printf 'subjectAltName=DNS:localhost\nbasicConstraints=CA:FALSE\n' > "$W/ext"
openssl req -newkey rsa:2048 -nodes -subj /CN=localhost -keyout "$D/server.key" -out "$W/server.csr" 2>/dev/null
openssl x509 -req -in "$W/server.csr" -CA "$W/ca.crt" -CAkey "$W/ca.key" -CAcreateserial -days 1 \
  -extfile "$W/ext" -out "$D/server.crt" 2>/dev/null
printf "listen_addresses = '127.0.0.1'\nport = %s\nunix_socket_directories = '%s/sock'\nssl = on\n" "$PORT" "$W" \
  >> "$D/postgresql.conf"
printf 'local all all scram-sha-256\nhostssl all all 127.0.0.1/32 scram-sha-256\n' > "$D/pg_hba.conf"
"$PGBIN/pg_ctl" -D "$D" -l "$W/server.log" -w start > /dev/null < /dev/null
PGPASSWORD=$SUPER "$PGBIN/psql" -qX -v ON_ERROR_STOP=1 -v pw="$PW" -h "$W/sock" -p "$PORT" -U super -d postgres <<'S'
create role app login password :'pw';
create database app owner app;
S
export DATABASE_URL="postgresql://app:$PW@localhost:$PORT/app?sslmode=verify-full" PROBE_CA=$W/ca.crt

FAILED=0
for app in "$NATIVE" "$PYTHON"; do
  name=$(basename "$app" | cut -d- -f1)
  for kind in sqlite pg; do
    where=$name; if [ $kind = sqlite ]; then where=$W/$name.db; fi
    began=$(date +%s.%N)
    timeout 240 "$app" $kind "$where" > "$W/$name.$kind" 2> "$W/$name.$kind.err" || true
    echo "$name on $kind: $(wc -l < "$W/$name.$kind") replies in $(echo "$(date +%s.%N) - $began" | bc) s"
    if [ "$(tail -n 1 "$W/$name.$kind")" != done ]; then
      echo "FAILED: $name on $kind did not finish"; FAILED=1
      tail -n 2 "$W/$name.$kind" | cut -c1-400; head -20 "$W/$name.$kind.err" | sed "s/$PW/[password]/g"
    fi
  done
  if diff "$W/$name.sqlite" "$W/$name.pg" > "$W/$name.diff"; then echo "ok: $name: the same replies"
  else echo "FAILED: $name: the replies differ"; FAILED=1; cut -c1-600 "$W/$name.diff" | head -20; fi
  if grep -qF "$PW" "$W/$name".*; then echo "FAILED: $name shows the password"; FAILED=1; fi
done
echo "$("$PGBIN/postgres" --version); $("$NEOJAC" --version)"
[ $FAILED = 0 ]
