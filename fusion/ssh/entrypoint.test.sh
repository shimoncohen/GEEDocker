#!/bin/bash
# Offline stub test for entrypoint.sh: a failing setup command must stop the script before sshd.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC="$SCRIPT_DIR/entrypoint.sh"

FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }

ROOT=""
epid=""
cleanup() {
    if [ -n "$epid" ]; then kill -KILL "$epid" 2>/dev/null || true; fi
    rm -rf "$ROOT"
}
trap cleanup EXIT

ROOT=$(mktemp -d)
LOG="$ROOT/calls.log"
COPY="$ROOT/entrypoint.sh"
KEYS="$ROOT/keys"
export ROOT LOG

# A renamed path would make the rewrite a no-op and the harness test nothing.
for p in /gevol/ /root/.ssh /opt/google/bin/ /etc/init.d/gefusion /usr/sbin/sshd /var/opt/google/run/; do
    grep -q -F "$p" "$SRC" || { echo "FAIL: $p not found in $SRC"; exit 1; }
done
sed -e "s|/gevol/|$ROOT/gevol/|g" \
    -e "s|/root/.ssh|$ROOT/root/.ssh|g" \
    -e "s|/opt/google/bin/|$ROOT/opt/google/bin/|g" \
    -e "s|/etc/init.d/gefusion|$ROOT/etc/init.d/gefusion|g" \
    -e "s|/usr/sbin/sshd|$ROOT/usr/sbin/sshd|g" \
    -e "s|/var/opt/google/run/|$ROOT/run/|g" "$SRC" >"$COPY"

mkdir -p "$ROOT/bin" "$ROOT/opt/google/bin" "$ROOT/etc/init.d" "$ROOT/usr/sbin"
cat >"$ROOT/stub" <<'EOF'
#!/bin/bash
name=$(basename "$0")
n=$(( $(grep -c "^$name " "$LOG" || true) + 1 ))
echo "$name $*" >> "$LOG"
[ "${STUB_FAIL:-}" = "$name:$n" ] && exit 7
if [ "${STUB_BLOCK:-}" = "$name" ]; then
    touch "$ROOT/started"
    for _ in $(seq 200); do
        [ -e "$ROOT/release" ] && exit 0
        sleep 0.1
    done
    exit 1
fi
exit 0
EOF
for s in "$ROOT/bin/install" "$ROOT/bin/ssh-keygen" "$ROOT/opt/google/bin/geconfigureassetroot" \
    "$ROOT/opt/google/bin/geselectassetroot" "$ROOT/etc/init.d/gefusion" "$ROOT/usr/sbin/sshd"; do
    cp "$ROOT/stub" "$s"
    chmod +x "$s"
done
export PATH="$ROOT/bin:$PATH"

echo key >"$KEYS"
export AUTHORIZED_KEYS_FILE="$KEYS"

reset() {
    : >"$LOG"
    rm -rf "$ROOT/gevol" "$ROOT/started" "$ROOT/release"
    [ "${1:-}" = volumes ] && { mkdir -p "$ROOT/gevol/fusion/assets/.config"; : >"$ROOT/gevol/fusion/assets/.config/volumes.xml"; }
    return 0
}

# Command names logged so far. ssh-keygen is left out: host-key setup is not part of the start sequence these cases check.
called() { cut -d' ' -f1 "$LOG" | grep -v '^ssh-keygen$' | tr '\n' ' ' || true; }

in_order() {
    local pos=0 p n
    for p in "$@"; do
        n=$(tail -n +$((pos + 1)) "$LOG" | grep -n -m1 -E "$p" | cut -d: -f1 || true)
        [ -n "$n" ] || return 1
        pos=$((pos + n))
    done
}

run_entry() { rc=0; timeout 20 bash "$COPY" >/dev/null 2>"$ROOT/err" || rc=$?; }

healthy() { # <label> <volumes|none> <geconfigureassetroot arg>
    reset "$2"
    run_entry
    [ "$rc" -eq 0 ] || fail "$1: exit $rc"
    in_order '^install ' '^install ' "^geconfigureassetroot $3" '^geselectassetroot ' '^gefusion start$' '^sshd -D$' \
        || fail "$1: wrong command order: $(called)"
}
healthy "healthy, no volumes.xml" none --new
healthy "healthy, volumes.xml present" volumes --fixmasterhost

failing() { # <STUB_FAIL> <volumes|none> <expected called names>
    reset "$2"
    STUB_FAIL="$1" run_entry
    [ "$rc" -eq 7 ] || fail "$1 ($2): exit $rc, want 7"
    [ "$(called)" = "$3 " ] || fail "$1 ($2): called '$(called)', want '$3 '"
}
failing install:1 none "install"
failing install:2 none "install install"
failing geconfigureassetroot:1 none "install install geconfigureassetroot"
failing geconfigureassetroot:1 volumes "install install geconfigureassetroot"
failing geselectassetroot:1 none "install install geconfigureassetroot geselectassetroot"
failing gefusion:1 none "install install geconfigureassetroot geselectassetroot gefusion"

for k in missing empty; do
    reset none
    export AUTHORIZED_KEYS_FILE="$ROOT/nokeys"
    [ "$k" = empty ] && : >"$AUTHORIZED_KEYS_FILE"
    run_entry
    [ "$rc" -eq 1 ] || fail "keys $k: exit $rc, want 1"
    grep -q "Authorized keys file $AUTHORIZED_KEYS_FILE is missing or empty" "$ROOT/err" || fail "keys $k: no stderr message"
    [ ! -s "$LOG" ] || fail "keys $k: commands ran: $(called)"
done
export AUTHORIZED_KEYS_FILE="$KEYS"

# Stand-ins for the two daemons: each writes its pid file and logs when SIGTERM stops it.
mkdir -p "$ROOT/run"
daemons=()
for name in gesystemmanager geresourceprovider; do
    bash -c 'trap "echo \"$1 stopped\" >> \"$LOG\"; exit 0" TERM; while :; do sleep 0.05; done' _ "$name" &
    daemons+=($!)
    echo $! >"$ROOT/run/$name.pid"
done

# No timeout wrapper: $! must be the entrypoint's own pid so the signal reaches only it.
reset none
STUB_BLOCK=sshd bash "$COPY" >/dev/null 2>&1 &
epid=$!
for _ in $(seq 200); do
    [ -e "$ROOT/started" ] && break
    sleep 0.1
done
[ -e "$ROOT/started" ] || fail "SIGTERM: sshd stub never started"
kill -TERM "$epid"
# sshd is never released: the trap must not wait for it to exit on its own.
for _ in $(seq 50); do
    kill -0 "$epid" 2>/dev/null || break
    sleep 0.1
done
if kill -0 "$epid" 2>/dev/null; then
    fail "SIGTERM: entrypoint still running 5s later"
    kill -KILL "$epid" 2>/dev/null || true
fi
wait "$epid" 2>/dev/null || true
epid=""
for d in "${daemons[@]}"; do
    if kill -0 "$d" 2>/dev/null; then fail "SIGTERM: daemon $d still running"; kill -KILL "$d"; fi
done
in_order '^geresourceprovider stopped$' '^gesystemmanager stopped$' || fail "SIGTERM: daemons not stopped in order: $(cat "$LOG")"
! grep -q '^gefusion stop' "$LOG" || fail "SIGTERM: ran gefusion stop, which cannot find the daemons"

if [ "$FAIL" -ne 0 ]; then echo FAILED; exit 1; fi
echo "all cases passed"
