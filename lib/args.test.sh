#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="$SCRIPT_DIR/args.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# Each case runs in a child bash so a failing realpath or a shell option cannot end this test.
# $1 = snippet run after sourcing the library; stdout is the snippet's output.
run() {
    bash -c "source '$LIB'; $1"
}

expect() {
    local name=$1 want=$2 got
    shift 2
    got=$(run "$1") || fail "$name: snippet exited $?"
    [ "$got" = "$want" ] || fail "$name: want [$want] got [$got]"
    echo "ok: $name"
}

# expect_fail <name> <want rc> <stderr substring> <snippet>: exit status, empty stdout, stderr containing Usage: and the substring.
expect_fail() {
    local name=$1 want_rc=$2 want_err=$3 rc=0 out err
    out=$(run "$4" 2>"$TMP/err") || rc=$?
    err=$(cat "$TMP/err")
    [ "$rc" -eq "$want_rc" ] || fail "$name: exit $rc, want $want_rc"
    [ -z "$out" ] || fail "$name: stdout [$out], want empty"
    case "$err" in *"$want_err"*) ;; *) fail "$name: stderr [$err] lacks [$want_err]" ;; esac
    case "$err" in *"Usage:"*) ;; *) fail "$name: stderr [$err] lacks Usage:" ;; esac
    echo "ok: $name"
}

mkdir -p "$TMP/dir with space"

expect "value, = form" "h1" 'parse_args host:HOST:value -- --host=h1; echo "$HOST"'
expect "value, space form" "h1" 'parse_args host:HOST:value -- --host h1; echo "$HOST"'
expect "value keeps '=' inside" "a=b" 'parse_args host:HOST:value -- --host=a=b; echo "$HOST"'
expect "bool" "1" 'parse_args entrypoint:EP:bool -- --entrypoint; echo "$EP"'
expect_fail "bool rejects = form" 2 "unknown option: --entrypoint=1" 'parse_args entrypoint:EP:bool -- --entrypoint=1'
expect_fail "unknown flag" 2 "unknown option: --bogus" 'HOST=d; parse_args host:HOST:value -- --bogus'
# parse_args exits, so the EXIT trap shows the variables as it left them (exit 0 in the trap keeps expect happy).
expect "unknown flag leaves presets alone, HOST is not --host" "d|0" \
    'HOST=d; EP=0; trap '\''echo "$HOST|$EP"; exit 0'\'' EXIT; parse_args host:HOST:value entrypoint:EP:bool -- --foo --host x 2>/dev/null'
expect_fail "flag outside spec" 2 "unknown option: --host" 'parse_args gevol:G:path -- --host x'
expect_fail "misalignment regression (--foo --host x) exits 2, no HOST=--host" 2 "unknown option: --foo" 'parse_args host:HOST:value -- --foo --host x'
expect_fail "positional argument" 2 "unknown option: x" 'parse_args host:HOST:value -- x'
expect_fail "stray --" 2 "unknown option: --" 'parse_args host:HOST:value -- --'
expect "repeated flag, last wins" "h2" 'parse_args host:HOST:value -- --host h1 --host=h2; echo "$HOST"'
expect "success returns 0 under set -eu" "ok" 'set -eu; parse_args host:HOST:value -- --host h; echo ok'
rc=0
help_out=$(run 'parse_args gevol:G:path entrypoint:EP:bool host:HOST:value -- --host h --help' 2>"$TMP/err") || rc=$?
[ "$rc" -eq 0 ] || fail "--help: exit $rc, want 0"
[ ! -s "$TMP/err" ] || fail "--help: stderr not empty: $(cat "$TMP/err")"
for want in 'Usage:' '--gevol GEVOL' '--entrypoint' '--host HOST' '--help'; do
    case "$help_out" in *"$want"*) ;; *) fail "--help: stdout [$help_out] lacks [$want]" ;; esac
done
case "$help_out" in *"--entrypoint "*) fail "--help: bool flag shows a placeholder: $help_out" ;; esac
echo "ok: --help"
expect_fail "bad flag before --help errors first" 2 "unknown option: --bogus" 'parse_args host:HOST:value -- --bogus --help'
expect "--tutorial does not match --tutorial_volume" "0|$TMP" \
    "T=0; parse_args tutorial:T:bool tutorial_volume:V:path -- --tutorial_volume=$TMP; echo \"\$T|\$V\""
expect "--tutorial bool still matches" "1" 'T=0; parse_args tutorial:T:bool -- --tutorial; echo "$T"'
expect "no args" "d" 'HOST=d; parse_args host:HOST:value --; echo "$HOST"'
expect "several flags, mixed forms" "h|1|t" \
    'parse_args host:HOST:value entrypoint:EP:bool tag:TAG:value -- --host h --entrypoint --tag=t; echo "$HOST|$EP|$TAG"'
expect "values with spaces and globs" "a b|x*y z" \
    'parse_args host:HOST:value tag:TAG:value -- --host "a b" --tag="x*y z"; echo "$HOST|$TAG"'
expect "value is not resolved" "./rel" 'parse_args host:HOST:value -- --host=./rel; echo "$HOST"'
expect "path made absolute" "$TMP" "cd '$TMP/dir with space' && parse_args gevol:G:path -- --gevol=..; echo \"\$G\""
expect "path, space form" "$TMP" "cd '$TMP/dir with space' && parse_args gevol:G:path -- --gevol ..; echo \"\$G\""
expect "path with a space" "$TMP/dir with space" \
    "parse_args gevol:G:path -- --gevol=\"$TMP/dir with space\"; echo \"\$G\""
expect "path last component missing" "$TMP/missing" "parse_args gevol:G:path -- --gevol=$TMP/missing; echo \"\$G\""
expect "path with missing parent kept as given" "/nonexistent-parent/x" \
    'parse_args gevol:G:path -- --gevol=/nonexistent-parent/x 2>/dev/null; echo "$G"'
expect "path empty value stays empty" "[]" 'G=d; parse_args gevol:G:path -- --gevol= 2>/dev/null; echo "[$G]"'
expect_fail "trailing path flag" 2 "option --gevol requires a value" 'parse_args gevol:G:path -- --gevol'
expect_fail "trailing value flag" 2 "option --host requires a value" 'parse_args host:HOST:value -- --host'
expect "value flag, = form, empty value" "[]" 'HOST=d; parse_args host:HOST:value -- --host=; echo "[$HOST]"'
expect "value flag, space form, empty value" "[]" 'HOST=d; parse_args host:HOST:value -- --host ""; echo "[$HOST]"'
expect_fail "value flag followed by a flag" 2 "option --host requires a value" \
    'parse_args host:HOST:value entrypoint:EP:bool -- --host --entrypoint'
expect_fail "value flag followed by --help" 2 "option --host requires a value" 'parse_args host:HOST:value -- --host --help'
expect "value starting with -- via = form" "--entrypoint" 'parse_args host:HOST:value -- --host=--entrypoint; echo "$HOST"'

# AC4 unit level: a failing realpath prints its own error line and the call still returns 0.
rc=0
bash -c "source '$LIB'; parse_args gevol:G:path -- --gevol=/nonexistent-parent/x" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 0 ] || fail "failed realpath: parse_args returned $rc"
echo "ok: failed realpath returns 0"

# AC7: CI shellchecks lib/args.sh without ignoring SC2148.
[ "$(head -1 "$LIB")" = "# shellcheck shell=bash" ] || fail "lib/args.sh must start with the shellcheck directive"
echo "ok: shellcheck directive"

# Wiring: the four run scripts, with stubbed docker/sudo/xhost, run from a foreign directory.
ROOT="$(dirname "$SCRIPT_DIR")"
LOG="$TMP/calls.log"
export LOG
mkdir -p "$TMP/stubs" "$TMP/cwd"
for tool in docker xhost; do
    # One write per call, one argument per line, so a backgrounded call cannot be seen half-written.
    printf '#!/bin/bash\nprintf "%%s\\n" CALL-%s "$@" >>"$LOG"\n' "$tool" >"$TMP/stubs/$tool"
done
printf '#!/bin/bash\nexec "$@"\n' >"$TMP/stubs/sudo"
chmod +x "$TMP/stubs/docker" "$TMP/stubs/xhost" "$TMP/stubs/sudo"

# AC1: each converted script sources the library and has no loop of its own.
for s in fusion/run.sh fusion/ssh/run.sh fusion/tutorial/run.sh server/run.sh runChain.sh geeBuild/build.sh; do
    grep -q 'lib/args.sh' "$ROOT/$s" || fail "$s does not source lib/args.sh"
    ! grep -q 'for arg in' "$ROOT/$s" || fail "$s still has its own for arg loop"
    echo "ok: $s sources lib/args.sh, no own loop"
done

# wire <dir/script> [args...]: sets RC, OUT (stdout) and ERR (stderr).
wire() {
    local script=$1
    shift
    : >"$LOG"
    RC=0
    OUT=$(cd "$TMP/cwd" && PATH="$TMP/stubs:$PATH" bash "$ROOT/$script" "$@" 2>"$TMP/wire.err") || RC=$?
    ERR=$(cat "$TMP/wire.err")
}

# check_usage_exit <name> <rc> <stderr substring>: error and Usage: on stderr, nothing on stdout, no stub call.
check_usage_exit() {
    local name=$1 want_rc=$2 want_err=$3
    [ "$RC" -eq "$want_rc" ] || fail "$name: exit $RC, want $want_rc"
    [ -z "$OUT" ] || fail "$name: stdout [$OUT], want empty"
    case "$ERR" in *"$want_err"*) ;; *) fail "$name: stderr [$ERR] lacks [$want_err]" ;; esac
    case "$ERR" in *"Usage:"*) ;; *) fail "$name: stderr [$ERR] lacks Usage:" ;; esac
    [ ! -s "$LOG" ] || fail "$name: unexpected calls: $(cat "$LOG")"
    echo "ok: $name"
}

# check_help <name> <flag>...: exit 0, usage with every flag on stdout, nothing on stderr, no stub call.
check_help() {
    local name=$1 flag
    shift
    [ "$RC" -eq 0 ] || fail "$name: exit $RC, want 0"
    [ -z "$ERR" ] || fail "$name: stderr [$ERR], want empty"
    [ ! -s "$LOG" ] || fail "$name: unexpected calls: $(cat "$LOG")"
    case "$OUT" in *"Usage:"*) ;; *) fail "$name: stdout [$OUT] lacks Usage:" ;; esac
    for flag in "$@"; do
        case "$OUT" in *"$flag"*) ;; *) fail "$name: stdout [$OUT] lacks [$flag]" ;; esac
    done
    echo "ok: $name"
}

# Backgrounded calls run after the script returns: wait for the last one's log line, never a fixed sleep.
wait_for_call() {
    local i
    for i in $(seq 1 100); do
        grep -qx -- "${2:-CALL-docker}" "$LOG" && return 0
        sleep 0.1
    done
    fail "$1: no ${2:-CALL-docker} call within 10s"
}

# check_log <name> <expected lines...>: the whole stub log, one line per argument.
check_log() {
    local name=$1 got want
    shift
    got=$(cat "$LOG")
    want=$(printf '%s\n' "$@")
    [ "$got" = "$want" ] || fail "$name: log differs"$'\n'"want:"$'\n'"$want"$'\n'"got:"$'\n'"$got"
    echo "ok: $name"
}

# check_exit <name> <expected stdout> <expected log lines...>: AC4, exit 1 and no docker call.
check_exit() {
    local name=$1 msg=$2
    shift 2
    [ "$RC" -eq 1 ] || fail "$name: exit $RC, want 1"
    [ "$OUT" = "$msg" ] || fail "$name: stdout [$OUT], want [$msg]"
    if [ "$#" -eq 0 ]; then
        [ ! -s "$LOG" ] || fail "$name: unexpected calls: $(cat "$LOG")"
        echo "ok: $name"
    else
        check_log "$name" "$@"
    fi
}

G="$TMP/g sp"
TUT="$TMP/tut sp"
KEYS="$TMP/k sp/keys"
PW="$TMP/pw"
mkdir -p "$G" "$TUT" "$TMP/k sp" "$TMP/g2/data"
echo "ssh-ed25519 AAAA test" >"$KEYS"
echo secret >"$PW"

# fusion/run.sh
wire fusion/run.sh --entrypoint --gevol="$G"
check_log "fusion entrypoint, gevol with a space" CALL-xhost CALL-xhost +si:localuser:root CALL-docker run --rm -it --entrypoint /bin/bash \
    --env=DISPLAY -v "$G/fusion:/gevol/fusion" -v /tmp/.X11-unix:/tmp/.X11-unix:ro --name fusioncontainer geefusion:v1 \
    CALL-xhost -si:localuser:root
wire fusion/run.sh --gevol "$G"
wait_for_call "fusion background" -si:localuser:root
check_log "fusion background, space form" CALL-xhost CALL-xhost +si:localuser:root CALL-docker run --rm \
    --env=DISPLAY -v "$G/fusion:/gevol/fusion" -v /tmp/.X11-unix:/tmp/.X11-unix:ro --name fusioncontainer geefusion:v1 \
    CALL-xhost -si:localuser:root
wire fusion/run.sh --gevol=/nonexistent-parent/x
check_exit "fusion missing-parent gevol" "No such path /nonexistent-parent/x"
wire fusion/run.sh --gevol=
check_exit "fusion empty gevol" "No such path "
wire fusion/run.sh --gevol
check_usage_exit "fusion trailing --gevol" 2 "option --gevol requires a value"

# fusion/tutorial/run.sh
wire fusion/tutorial/run.sh --entrypoint --gevol "$G" --tutorial_volume="$TUT"
check_log "tutorial entrypoint, spaces in both volumes" CALL-xhost CALL-xhost +si:localuser:root CALL-docker run --rm -it --entrypoint /bin/bash \
    --env=DISPLAY -v "$G/fusion:/gevol/fusion" -v "$TUT:/opt/google/share/tutorials/fusion" \
    -v /tmp/.X11-unix:/tmp/.X11-unix:ro --name fusioncontainer fusiontutorial:v1 CALL-xhost -si:localuser:root
wire fusion/tutorial/run.sh --tutorial_volume "$TUT" --gevol="$G"
wait_for_call "tutorial background" -si:localuser:root
check_log "tutorial background" CALL-xhost CALL-xhost +si:localuser:root CALL-docker run --rm -d \
    --env=DISPLAY -v "$G/fusion:/gevol/fusion" -v "$TUT:/opt/google/share/tutorials/fusion" \
    -v /tmp/.X11-unix:/tmp/.X11-unix:ro --name fusioncontainer fusiontutorial:v1 \
    CALL-docker wait "" CALL-xhost -si:localuser:root
wire fusion/tutorial/run.sh --gevol="$G" --tutorial_volume=/nonexistent-parent/x
check_exit "tutorial missing-parent tutorial_volume" "No such path /nonexistent-parent/x"

# fusion/ssh/run.sh
wire fusion/ssh/run.sh --entrypoint --gevol="$G" --authorized_keys "$KEYS"
check_log "ssh keys path with a space is one -v argument" CALL-docker run --rm -it --entrypoint /bin/bash \
    --cap-add DAC_READ_SEARCH -p 127.0.0.1:30022:22 -v "$KEYS:/run/secrets/authorized_keys:ro" \
    -v "$G/fusion:/gevol/fusion" --name fusioncontainer geefusion-ssh:v1
wire fusion/ssh/run.sh --authorized_keys="$KEYS" --gevol "$G"
wait_for_call "ssh background"
check_log "ssh background" CALL-docker run --rm --cap-add DAC_READ_SEARCH -p 127.0.0.1:30022:22 \
    -v "$KEYS:/run/secrets/authorized_keys:ro" -v "$G/fusion:/gevol/fusion" --name fusioncontainer geefusion-ssh:v1
wire fusion/ssh/run.sh --gevol=/nonexistent-parent/x --authorized_keys="$KEYS"
check_exit "ssh missing-parent gevol" "No such path /nonexistent-parent/x"

# server/run.sh (gevol has data/, so one docker call)
wire server/run.sh --gevol "$TMP/g2" --admin_password_file="$PW" --host h1 --entrypoint
check_log "server entrypoint and host" CALL-docker run --entrypoint /bin/bash -it -h h1 \
    -v "$TMP/g2/server:/gevol/server" \
    -v "$PW:/run/secrets/gee_admin_password:ro" -v "$TMP/g2/data:/var/opt/google/pgsql/data" \
    --name servercontainer -p 127.0.0.1:8081:80 geeserver:v1
wire server/run.sh --gevol="$TMP/g2" --admin_password_file "$PW"
check_log "server detached, no host" CALL-docker run -d \
    -v "$TMP/g2/server:/gevol/server" \
    -v "$PW:/run/secrets/gee_admin_password:ro" -v "$TMP/g2/data:/var/opt/google/pgsql/data" \
    --name servercontainer -p 127.0.0.1:8081:80 geeserver:v1
wire server/run.sh --gevol=/nonexistent-parent/x --admin_password_file="$PW"
check_exit "server missing-parent gevol" "No such path /nonexistent-parent/x"

# geeBuild/build.sh: relative sourcing from a foreign directory
wire geeBuild/build.sh --tag v2
check_log "build.sh, --tag v2" CALL-docker build --rm --build-arg TAG=v2 -t geebuild:v1 -f Dockerfile .

# runChain.sh: the three docker build argument lists (its other docker calls are logged as well)
: >"$LOG"
(cd "$ROOT" && PATH="$TMP/stubs:$PATH" bash runChain.sh --tag=v2 --test --tutorial >/dev/null 2>&1) || fail "runChain.sh exited $?"
CHAIN_BUILDS=$(grep -c '^build$' "$LOG" || true)
[ "$CHAIN_BUILDS" -eq 5 ] || fail "runChain: want 5 docker build calls, got $CHAIN_BUILDS"
for want in \
    "build --rm --build-arg TAG=v2 -t geebuild:v1 -f Dockerfile ." \
    "build --rm --target test -t geetest:v1 --build-arg TAG=v2 ../geeBuild" \
    "build --rm --no-cache -t fusiontutorial:v1 -f Dockerfile ."; do
    # shellcheck disable=SC2086 # intentional splitting into the expected argument list
    expected=$(printf '%s\n' CALL-docker $want)
    grep -qzF "$expected"$'\n' "$LOG" || fail "runChain: no docker call [$want] in log"$'\n'"$(cat "$LOG")"
done
echo "ok: runChain.sh docker build argument lists"

# Every parsed script: unknown flag, value flag without a value, --help. All must exit before any stub call.
# row: script|value flag|help flags (space separated)
while IFS='|' read -r s vflag hflags; do
    wire "$s" --bogus
    check_usage_exit "$s unknown flag" 2 "unknown option: --bogus"
    wire "$s" "--$vflag"
    check_usage_exit "$s --$vflag without a value" 2 "option --$vflag requires a value"
    wire "$s" --help
    # shellcheck disable=SC2086 # intentional splitting into the flag list
    check_help "$s --help" $hflags --help
done <<'EOF'
fusion/run.sh|gevol|--gevol --entrypoint
fusion/ssh/run.sh|authorized_keys|--gevol --authorized_keys --entrypoint
fusion/tutorial/run.sh|tutorial_volume|--gevol --tutorial_volume --entrypoint
server/run.sh|host|--gevol --entrypoint --host --admin_password_file
runChain.sh|tag|--tag --test --tutorial
geeBuild/build.sh|tag|--tag
EOF

wire server/run.sh --foo --host x
check_usage_exit "server --foo --host x" 2 "unknown option: --foo"

echo "all args tests passed"
