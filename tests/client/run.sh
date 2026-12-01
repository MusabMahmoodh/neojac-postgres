#!/usr/bin/env bash
# The client against a real Postgres of its own, and against servers that misbehave, as built native and cpython apps.
# Needs: NEOJAC (the neojac to use), PGBIN (Postgres's programs), WORK (a directory that does not exist yet),
# openssl 3.5 and python3. It uses PORT (55900) and the port after it, stops only the server it started, and deletes
# nothing. WORK then holds this run's test passwords and keys, readable by you alone: delete it when you are done.
set -eu
: "${NEOJAC:?}" "${PGBIN:?}" "${WORK:?}"
PORT=${PORT:-55900}; HERE=$(cd "$(dirname "$0")" && pwd); REPO=$(cd "$HERE/../.." && pwd)
umask 077
mkdir "$WORK"; W=$(cd "$WORK" && pwd); D=$W/data; HELPER=; HELP=
stop() {
  if [ -n "$HELPER" ]; then kill "$HELPER" 2>/dev/null || true; fi
  if [ -f "$D/postmaster.pid" ]; then "$PGBIN/pg_ctl" -D "$D" -m fast -w stop > /dev/null || true; fi
}
trap stop EXIT
for p in "$PORT" $((PORT + 1)); do
  if (exec 3<> "/dev/tcp/127.0.0.1/$p") 2>/dev/null; then echo "port $p is taken"; exit 1; fi
done

mkdir "$W/pgclient" "$W/sock"
cp -r "$REPO/client" "$REPO/impl" "$REPO/store.jac" "$W/pgclient/"; cp -r "$HERE/probe" "$W/probe"
printf '[project]\nname = "pgclient"\nkind = "library"\n' > "$W/pgclient/jac.toml"
cp "$REPO/archwire.jac" "$W/pgclient/archwire.jac"
cd "$W/probe"
for s in nat py; do "$NEOJAC" check --space $s; done
"$NEOJAC" check
for app in clientnative clientpython; do
  "$NEOJAC" build $app > "$W/build.log" 2>&1 || { head -40 "$W/build.log"; exit 1; }
done
NATIVE=$(ls -d "$W"/probe/dist/clientnative*); if [ -d "$NATIVE" ]; then NATIVE=$NATIVE/clientnative; fi
PYTHON=$W/probe/dist/clientpython/clientpython

PW=$(openssl rand -hex 16); SUPER=$(openssl rand -hex 16); printf '%s' "$SUPER" > "$W/super"
"$PGBIN/initdb" -D "$D" -U super --pwfile="$W/super" -A scram-sha-256 -E UTF8 --locale=C > "$W/initdb.log"
cert() { # name, subjectAltName, more arguments for openssl x509
  local n=$1 san=$2; shift 2
  printf 'subjectAltName=%s\nbasicConstraints=CA:FALSE\n' "$san" > "$W/$n.ext"
  openssl req -newkey rsa:2048 -nodes -subj "/CN=$n" -keyout "$W/$n.key" -out "$W/$n.csr" 2>/dev/null
  openssl x509 -req -in "$W/$n.csr" -CA "$W/ca.crt" -CAkey "$W/ca.key" -CAcreateserial -out "$W/$n.crt" \
    -extfile "$W/$n.ext" "$@" 2>/dev/null
}
for n in ca otherca; do
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=$n" -keyout "$W/$n.key" -out "$W/$n.crt" \
    -addext keyUsage=critical,keyCertSign 2>/dev/null
done
cert good 'DNS:localhost,IP:127.0.0.1' -days 1
cert wronghost DNS:db.example.org -days 1
cert expired 'DNS:localhost,IP:127.0.0.1' -not_before 20250101000000Z -not_after 20250201000000Z
use() { cp "$W/$1.crt" "$D/server.crt"; cp "$W/$1.key" "$D/server.key"; }
use good
cat >> "$D/postgresql.conf" <<C
listen_addresses = '127.0.0.1'
port = $PORT
unix_socket_directories = '$W/sock'
ssl = on
C
printf 'local all all scram-sha-256\nhost all all 127.0.0.1/32 scram-sha-256\n' > "$D/pg_hba.conf"
"$PGBIN/pg_ctl" -D "$D" -l "$W/server.log" -w start > /dev/null < /dev/null
super() { PGPASSWORD=$SUPER "$PGBIN/psql" -qAtX -v ON_ERROR_STOP=1 -h "$W/sock" -p "$PORT" -U super "$@"; }
sql() { super -d "$1" -c "$2" < /dev/null; }
reload() { "$PGBIN/pg_ctl" -D "$D" reload > /dev/null; sleep 1; }
super -d postgres -v pw="$PW" <<'S'
create role app login password :'pw';
create database app owner app;
S
sql app 'create table probe (n int); grant insert on probe to app'

FAILED=0; RAN=0; : > "$W/allerr"
expect() { # label, the text to find, step, VAR=value...
  local label=$1 want=$2 step=$3 app out verdict; shift 3
  for app in "$NATIVE" "$PYTHON"; do
    if [ -n "$HELP" ]; then
      : > "$W/helper.out"
      # shellcheck disable=SC2086
      python3 -I $HELP > "$W/helper.out" 2>&1 & HELPER=$!
      for _ in $(seq 50); do if grep -q ready "$W/helper.out"; then break; fi; sleep 0.1; done
    fi
    out=$(env "$@" timeout 20 "$app" "$step" 2> "$W/err" | tr '\n' ';') || true
    cat "$W/err" >> "$W/allerr"
    if [ -n "$HELPER" ]; then kill "$HELPER" 2>/dev/null || true; wait "$HELPER" 2>/dev/null || true; HELPER=; fi
    RAN=$((RAN + 1)); verdict=ok
    case "$out" in *"$want"*"in time;") ;; *) verdict=FAILED ;; esac
    case "$out$(cat "$W/err")" in *"$PW"*) verdict="FAILED, the password is shown" ;; esac
    echo "$verdict: $label ($(basename "$app" | cut -d- -f1)): ${out//$PW/[password]}"
    if [ "$verdict" != ok ]; then FAILED=$((FAILED + 1)); head -5 "$W/err" | sed "s/$PW/[password]/g"; fi
  done
}
URL="postgres://app:$PW@localhost:$PORT/app"; CA=PROBE_CA=$W/ca.crt
expect "a good login and values" "open;values ok;" values "PROBE_URL=$URL" "$CA"
expect "large values" "open;large ok;" large "PROBE_URL=$URL" "$CA"
expect "errors and notices" "open;errors ok;" errors "PROBE_URL=$URL" "$CA"
expect "an IP address" "open;" none "PROBE_URL=postgres://app:$PW@127.0.0.1:$PORT/app" "$CA"
expect "a server that does not answer a statement" "lost: the server took too long to answer;" sleep "PROBE_URL=$URL" "$CA"
expect "a wrong password" "refused: the server refused the login" none "PROBE_URL=postgres://app:wrong@localhost:$PORT/app" "$CA"
expect "another CA" "refused: the server's certificate was refused" none "PROBE_URL=$URL" "PROBE_CA=$W/otherca.crt"
expect "the system's CAs only" "refused: the server's certificate was refused" none "PROBE_URL=$URL"
expect "a CA file that is not there" "refused: the CA file could not be read" none "PROBE_URL=$URL" "PROBE_CA=$W/none"
expect "nothing listens" "lost: the server could not be reached" none "PROBE_URL=postgres://app:$PW@127.0.0.1:$((PORT + 1))/app" "$CA"
expect "no such host" "lost: " none "PROBE_URL=postgres://app:$PW@no-such-host.invalid:$PORT/app" "$CA"
for c in wronghost expired; do
  use $c; reload; expect "a certificate: $c" "refused: the server's certificate was refused" none "PROBE_URL=$URL" "$CA"
done
use good; sql postgres 'alter system set ssl = off'; reload
expect "a server without TLS" "refused: the server does not offer TLS" none "PROBE_URL=$URL" "$CA"

URL="postgres://app:$PW@127.0.0.1:$((PORT + 1))/app"; OFF=PROBE_TLS=off
for pair in "good|open;" "signature|refused: the server did not prove" "nonce|refused: the server's nonce" \
  "rounds|refused: the server asks for 500000000" "no-final|refused: the server's login steps" \
  "md5|refused: the server does not ask for a SCRAM" "cleartext|refused: the server does not ask for a SCRAM" \
  "no-password|refused: the server does not ask for a SCRAM" "huge|lost: the server sent a message of a size" \
  "silent|lost: connecting to the server took too long" "drip|lost: connecting to the server took too long" \
  "not-a-server|lost: "; do
  HELP="$HERE/hostile.py $((PORT + 1)) ${pair%%|*} $PW"
  expect "a made-up server: ${pair%%|*}" "${pair#*|}" none "PROBE_URL=$URL" $OFF
done

for pair in "before|0" "part|0" "reply|2"; do
  mode=${pair%%|*}; want=${pair##*|}; sql app 'truncate probe'
  HELP="$HERE/proxy.py $((PORT + 1)) $PORT $mode"
  expect "cut at COMMIT: $mode" "COMMIT sent: True;" commit "PROBE_URL=$URL" $OFF
  sleep 1; kept=$(sql app 'select count(*) from probe'); RAN=$((RAN + 1))
  if [ "$kept" = "$want" ]; then echo "ok: rows the database kept after '$mode': $kept of 2"
  else echo "FAILED: rows the database kept after '$mode': $kept, not $want"; FAILED=$((FAILED + 1)); fi
done
grep "rows in" "$W/allerr" || true
echo "$RAN checks, $FAILED failed; $("$PGBIN/postgres" --version); $("$NEOJAC" --version)"
[ "$FAILED" = 0 ]
