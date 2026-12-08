#!/bin/bash
# Runs install.sh against a stub docker; STATE picks what the stub reports for geefusion-ssh:v1.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export LOG="$TMP/calls.log"

cat >"$TMP/docker" <<'EOF'
#!/bin/bash
echo "$*" >>"$LOG"
case "$1 $2" in
    "image inspect") [ "$STATE" != none ] ;;
    "run --pull") [ "$STATE" = old ] || [ "$STATE" = old-busy ] ;;
    "rmi geefusion-ssh:v1") [ "$STATE" != old-busy ] ;;
    *) true ;;
esac
EOF
chmod +x "$TMP/docker"

fail() { echo "FAIL $1"; exit 1; }

# case <name> <STATE> <expected exit> <expected rmi calls> <expected build calls>
case_() {
    : >"$LOG"
    local rc=0
    (cd "$SCRIPT_DIR" && STATE=$2 PATH="$TMP:$PATH" bash ./install.sh) >/dev/null 2>&1 || rc=$?
    [ "$rc" = "$3" ] || fail "$1: exit $rc, want $3"
    [ "$(grep -c '^rmi ' "$LOG")" = "$4" ] || fail "$1: rmi calls: $(cat "$LOG")"
    [ "$(grep -c '^build ' "$LOG")" = "$5" ] || fail "$1: build calls: $(cat "$LOG")"
    echo "ok: $1"
}

case_ "old image with root login is removed before the build" old 0 1 1
case_ "current image is kept" current 0 0 1
case_ "no image: nothing to remove" none 0 0 1
case_ "old image that cannot be removed stops before the build" old-busy 1 1 0
