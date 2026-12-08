#!/bin/bash
# Offline stub test for entrypoint.sh: the script must stay up after startup and stop promptly on SIGTERM.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC="${ENTRYPOINT_SRC:-$SCRIPT_DIR/entrypoint.sh}"

FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }

ROOT=""
epid=""
cleanup() {
    if [ -n "$epid" ]; then kill -KILL "$epid" 2>/dev/null || true; fi
    if [ -s "$ROOT/sleep.pid" ]; then kill "$(cat "$ROOT/sleep.pid")" 2>/dev/null || true; fi
    rm -rf "$ROOT"
}
trap cleanup EXIT

ROOT=$(mktemp -d)
LOG="$ROOT/calls.log"
COPY="$ROOT/entrypoint.sh"
export ROOT LOG

# A renamed path would make the rewrite a no-op and the harness test nothing.
for p in /gevol/ /opt/google/bin/ /opt/google/gehttpd/ /var/opt/google/pgsql/data /opt/myapp/ /etc/init.d/geserver; do
    grep -q -F "$p" "$SRC" || { echo "FAIL: $p not found in $SRC"; exit 1; }
done
# The pgsql rule comes first so the generic /opt/google/ rule cannot mangle it.
sed -e "s|/var/opt/google/pgsql/data|$ROOT/pgdata|g" \
    -e "s|/opt/google/|$ROOT/opt/google/|g" \
    -e "s|/opt/myapp/|$ROOT/opt/myapp/|g" \
    -e "s|/etc/init.d/geserver|$ROOT/etc/init.d/geserver|g" \
    -e "s|/gevol/|$ROOT/gevol/|g" "$SRC" >"$COPY"

mkdir -p "$ROOT/bin" "$ROOT/opt/google/bin" "$ROOT/opt/google/gehttpd/bin" "$ROOT/opt/google/gehttpd/conf.d" "$ROOT/etc/init.d" "$ROOT/pgdata"
: >"$ROOT/pgdata/postgresql.conf"
: >"$LOG"
cat >"$ROOT/stub" <<'EOF'
#!/bin/bash
echo "$(basename "$0") $*" >> "$LOG"
exit 0
EOF
for s in "$ROOT/opt/google/gehttpd/bin/htpasswd" "$ROOT/opt/google/bin/geconfigurepublishroot" \
    "$ROOT/opt/google/bin/geselectpublishroot" "$ROOT/etc/init.d/geserver" "$ROOT/bin/chown"; do
    cp "$ROOT/stub" "$s"
    chmod +x "$s"
done
cat >"$ROOT/bin/sleep" <<'EOF'
#!/bin/bash
[ "${1:-}" = infinity ] && echo $$ >"$ROOT/sleep.pid"
exec /bin/sleep "$@"
EOF
chmod +x "$ROOT/bin/sleep"
export PATH="$ROOT/bin:$PATH"

echo secret >"$ROOT/password"
export ADMIN_PASSWORD_FILE="$ROOT/password"

in_order() {
    local pos=0 p n
    for p in "$@"; do
        n=$(tail -n +$((pos + 1)) "$LOG" | grep -n -m1 -E "$p" | cut -d: -f1 || true)
        [ -n "$n" ] || return 1
        pos=$((pos + n))
    done
}

for k in missing empty; do
    export ADMIN_PASSWORD_FILE="$ROOT/nopassword"
    [ "$k" = empty ] && : >"$ADMIN_PASSWORD_FILE"
    rc=0
    timeout 20 bash "$COPY" >/dev/null 2>"$ROOT/err" || rc=$?
    [ "$rc" -eq 1 ] || fail "password $k: exit $rc, want 1"
    grep -q "Admin password file $ADMIN_PASSWORD_FILE is missing or empty" "$ROOT/err" || fail "password $k: no stderr message"
    [ ! -s "$LOG" ] || fail "password $k: commands ran: $(cat "$LOG")"
done
export ADMIN_PASSWORD_FILE="$ROOT/password"

# No timeout wrapper: $! must be the entrypoint's own pid so the signal reaches only it.
bash "$COPY" >"$ROOT/out" 2>&1 &
epid=$!
for _ in $(seq 200); do
    grep -q '^geserver start$' "$LOG" && break
    sleep 0.1
done
grep -q '^geserver start$' "$LOG" || fail "stays up: geserver start never ran"
sleep 1
kill -0 "$epid" 2>/dev/null || fail "stays up: entrypoint exited after startup"
in_order '^htpasswd ' '^geconfigurepublishroot ' '^geselectpublishroot ' '^geserver start$' \
    || fail "stays up: wrong command order: $(cat "$LOG")"

kill -TERM "$epid"
for _ in $(seq 20); do
    kill -0 "$epid" 2>/dev/null || break
    sleep 0.1
done
if kill -0 "$epid" 2>/dev/null; then
    fail "SIGTERM: entrypoint still running 2s later"
    kill -KILL "$epid" 2>/dev/null || true
fi
rc=0
wait "$epid" 2>/dev/null || rc=$?
epid=""
[ "$rc" -eq 0 ] || fail "SIGTERM: exit $rc, want 0"
[ "$(grep -c '^geserver stop$' "$LOG")" -eq 1 ] || fail "SIGTERM: want exactly one geserver stop: $(cat "$LOG")"
in_order '^geserver start$' '^geserver stop$' || fail "SIGTERM: geserver stop not after geserver start: $(cat "$LOG")"
grep -q '^Stopping gee server service$' "$ROOT/out" || fail "SIGTERM: no stop message in output"

if [ "$FAIL" -ne 0 ]; then echo FAILED; exit 1; fi
echo "all cases passed"
