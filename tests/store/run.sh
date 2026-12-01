#!/usr/bin/env bash
# The same calls on neojac's sqlite plugin and on pgstore, with a real Postgres of its own over TLS, as native and
# cpython apps: the replies must be the same.
# Needs: NEOJAC, PGBIN (Postgres 17 or newer), WORK (a directory that does not exist yet), openssl and python3.
# It uses PORT (55910) and the port after it, stops only the server it started, and deletes nothing. WORK then holds this run's test
# passwords and keys, readable by you alone: delete it when you are done.
set -eu
: "${NEOJAC:?}" "${PGBIN:?}" "${WORK:?}"
PORT=${PORT:-55910}; HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(cd "$HERE/../.." && pwd)
umask 077
mkdir "$WORK"; W=$(cd "$WORK" && pwd); D=$W/data; HELPER=
export NEOJAC_CACHE_DIR=${NEOJAC_CACHE_DIR:-$W/cache}
stop() {
  if [ -n "$HELPER" ]; then kill "$HELPER" 2>/dev/null || true; fi
  if [ -f "$D/postmaster.pid" ]; then "$PGBIN/pg_ctl" -D "$D" -m fast -w stop > /dev/null || true; fi
}
trap stop EXIT
for p in "$PORT" $((PORT + 1)); do
  if (exec 3<> "/dev/tcp/127.0.0.1/$p") 2>/dev/null; then echo "port $p is taken"; exit 1; fi
done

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
printf 'local all all scram-sha-256\nhost all all 127.0.0.1/32 scram-sha-256\n' > "$D/pg_hba.conf"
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
kept() { # schema: the ids it holds, its mark, and how many tokens
  PGPASSWORD=$SUPER "$PGBIN/psql" -qAtX -h "$W/sock" -p "$PORT" -U super -d app -c "select (select coalesce(string_agg(id, ',' order by id), '-') from $1.rows), (select mark from $1.meta), (select count(*) from $1.writes)" < /dev/null
}
MAYBE="the connection was lost during a save, which may or may not have been kept"
STOPPED="restart this instance: a save that it reported as failed was kept, or may have been, so the graph in its memory can't be trusted. The stored graph is whole"
broken() { # name, what the proxy does, what the program says, what the database keeps, seconds between the calls
  local name=$1 how=$2 want=$3 holds=$4 pause=${5:-0} app n schema out got proof=cut
  case $how in hold) proof=held ;; reply*) proof=dropped ;; esac
  for app in "$NATIVE" "$PYTHON"; do
    n=$(basename "$app" | cut -d- -f1); schema=${name}_$n
    DATABASE_URL="postgresql://app:$PW@127.0.0.1:$PORT/app" "$app" make "$schema" > "$W/make.out" 2>&1 || true
    # shellcheck disable=SC2086
    python3 -I "$HERE/proxy.py" $((PORT + 1)) "$PORT" $how > "$W/proxy.out" 2>&1 & HELPER=$!
    for _ in $(seq 50); do if grep -q ready "$W/proxy.out"; then break; fi; sleep 0.1; done
    out=$(DATABASE_URL="postgresql://app:$PW@127.0.0.1:$((PORT + 1))/app" timeout 60 "$app" saves "$schema" "$pause" 2> "$W/err" | tr '\n' ';') || true
    kill "$HELPER" 2>/dev/null || true; wait "$HELPER" 2>/dev/null || true; HELPER=
    got=$(kept "$schema" | tr '\n' ' ')
    if [ "$out" = "$want" ] && [ "${got% }" = "$holds" ] && grep -qx "$proof" "$W/proxy.out"; then
      echo "ok: $name ($n): $(tr '\n' ';' < "$W/err")"
    else
      FAILED=1; echo "FAILED: $name ($n): $out | kept: $got | proxy: $(tr '\n' ' ' < "$W/proxy.out") | $(head -5 "$W/err" | sed "s/$PW/[password]/g")"
    fi
  done
}
ALL="first: 1;mark: 1;second: 2;done;"
for how in begun before part reply hold; do broken "cut_$how" $how "$ALL" "first,second|2|2"; done
broken dark_kept "reply 6" "first: $MAYBE;mark: $STOPPED;second: $STOPPED;done;" "first|1|1" 4
broken dark_lost "before 6" "first: $MAYBE;mark: 0;second: 1;done;" "second|1|1" 4
echo "$("$PGBIN/postgres" --version); $("$NEOJAC" --version)"
[ $FAILED = 0 ]
