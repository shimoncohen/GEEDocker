#!/bin/bash
# Offline stub test for fusion/entrypoint.sh and fusion/tutorial/entrypoint.sh: a failing setup command must stop the
# script before Fusion starts.
set -euo pipefail

DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }

ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT
LOG="$ROOT/calls.log"
export ROOT LOG

mkdir -p "$ROOT/opt/google/bin" "$ROOT/etc/init.d"
cat >"$ROOT/stub" <<'EOF'
#!/bin/bash
name=$(basename "$0")
n=$(( $(grep -c "^$name " "$LOG" || true) + 1 ))
echo "$name $*" >> "$LOG"
[ "${STUB_FAIL:-}" = "$name:$n" ] && exit 7
exit 0
EOF
for s in opt/google/bin/geconfigureassetroot opt/google/bin/geselectassetroot opt/google/bin/fusion \
    etc/init.d/gefusion download_tutorial.sh; do
    cp "$ROOT/stub" "$ROOT/$s"
    chmod +x "$ROOT/$s"
done

# <entrypoint> <paths the rewrite must find>...: writes the rewritten copy to $ROOT/entrypoint.sh.
rewrite() {
    local src=$1 p; shift
    # A renamed path would make the rewrite a no-op and the harness test nothing.
    for p in "$@"; do grep -q -F "$p" "$src" || { echo "FAIL: $p not found in $src"; exit 1; }; done
    sed -e "s|/gevol/|$ROOT/gevol/|g" \
        -e "s|/opt/google/|$ROOT/opt/google/|g" \
        -e "s|/etc/init.d/gefusion|$ROOT/etc/init.d/gefusion|g" \
        -e "s| /download_tutorial.sh| $ROOT/download_tutorial.sh|g" "$src" >"$ROOT/entrypoint.sh"
}

reset() {
    : >"$LOG"
    rm -rf "$ROOT/gevol" "$ROOT/opt/google/share"
    [ -z "${1:-}" ] || { mkdir -p "$1/.config"; : >"$1/.config/volumes.xml"; }
    return 0
}

called() { cut -d' ' -f1 "$LOG" | tr '\n' ' ' || true; }

run_entry() { rc=0; STUB_FAIL=${1:-} timeout 20 bash "$ROOT/entrypoint.sh" >/dev/null 2>&1 || rc=$?; }

# <label> <asset root with volumes.xml, or ""> <geconfigureassetroot arg> <expected called names>
healthy() {
    reset "$2"
    run_entry
    [ "$rc" -eq 0 ] || fail "$1: exit $rc"
    [ "$(called)" = "$4 " ] || fail "$1: called '$(called)', want '$4 '"
    grep -q "^geconfigureassetroot $3" "$LOG" || fail "$1: geconfigureassetroot not called with $3"
}

# <label> <STUB_FAIL> <expected called names>
failing() {
    reset ""
    run_entry "$2"
    [ "$rc" -eq 7 ] || fail "$1 $2: exit $rc, want 7"
    [ "$(called)" = "$3 " ] || fail "$1 $2: called '$(called)', want '$3 '"
}

rewrite "$DIR/entrypoint.sh" /gevol/ /opt/google/bin/ /etc/init.d/gefusion
healthy "fusion, no volumes.xml" "" --new "geconfigureassetroot geselectassetroot gefusion fusion"
healthy "fusion, volumes.xml present" "$ROOT/gevol/fusion/assets" --fixmasterhost \
    "geconfigureassetroot geselectassetroot gefusion fusion"
failing fusion geconfigureassetroot:1 "geconfigureassetroot"
failing fusion geselectassetroot:1 "geconfigureassetroot geselectassetroot"
failing fusion gefusion:1 "geconfigureassetroot geselectassetroot gefusion"

rewrite "$DIR/tutorial/entrypoint.sh" /opt/google/share/ /opt/google/bin/ /etc/init.d/gefusion " /download_tutorial.sh"
tutorial_root=$ROOT/opt/google/share/tutorials/fusion/assets
healthy "tutorial, no volumes.xml" "" --new \
    "geconfigureassetroot geselectassetroot download_tutorial.sh gefusion fusion"
healthy "tutorial, volumes.xml present" "$tutorial_root" --fixmasterhost \
    "geconfigureassetroot geselectassetroot download_tutorial.sh gefusion fusion"
failing tutorial geconfigureassetroot:1 "geconfigureassetroot"
failing tutorial geselectassetroot:1 "geconfigureassetroot geselectassetroot"
failing tutorial download_tutorial.sh:1 "geconfigureassetroot geselectassetroot download_tutorial.sh"
failing tutorial gefusion:1 "geconfigureassetroot geselectassetroot download_tutorial.sh gefusion"

if [ "$FAIL" -ne 0 ]; then echo FAILED; exit 1; fi
echo "all cases passed"
