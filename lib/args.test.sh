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

mkdir -p "$TMP/dir with space"

expect "value, = form" "h1" 'parse_args host:HOST:value -- --host=h1; echo "$HOST"'
expect "value, space form" "h1" 'parse_args host:HOST:value -- --host h1; echo "$HOST"'
expect "value keeps '=' inside" "a=b" 'parse_args host:HOST:value -- --host=a=b; echo "$HOST"'
expect "bool" "1" 'parse_args entrypoint:EP:bool -- --entrypoint; echo "$EP"'
expect "bool ignores = form" "0" 'EP=0; parse_args entrypoint:EP:bool -- --entrypoint=1; echo "$EP"'
expect "preset variables untouched" "d|0" 'HOST=d; EP=0; parse_args host:HOST:value entrypoint:EP:bool -- --bogus=1; echo "$HOST|$EP"'
expect "flag outside spec ignored" "unset" 'parse_args gevol:G:path -- --host x; echo "${HOST-unset}"'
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
expect "trailing path flag leaves empty" "[]" 'G=d; parse_args gevol:G:path -- --gevol 2>/dev/null; echo "[$G]"'
expect "trailing value flag leaves empty" "[]" 'HOST=d; parse_args host:HOST:value -- --host; echo "[$HOST]"'
expect "trailing flag is safe under set -e -u" "[]" \
    'set -eu; HOST=d; parse_args host:HOST:value -- --host; echo "[$HOST]"'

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

# wire <dir/script> [args...]: sets RC and OUT (stdout only).
wire() {
    local script=$1
    shift
    : >"$LOG"
    RC=0
    OUT=$(cd "$TMP/cwd" && PATH="$TMP/stubs:$PATH" bash "$ROOT/$script" "$@" 2>/dev/null) || RC=$?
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
wire fusion/run.sh --gevol "$G" --entrypoint=1
wait_for_call "fusion background" -si:localuser:root
check_log "fusion background, space form, --entrypoint=1 ignored" CALL-xhost CALL-xhost +si:localuser:root CALL-docker run --rm \
    --env=DISPLAY -v "$G/fusion:/gevol/fusion" -v /tmp/.X11-unix:/tmp/.X11-unix:ro --name fusioncontainer geefusion:v1 \
    CALL-xhost -si:localuser:root
wire fusion/run.sh --gevol=/nonexistent-parent/x
check_exit "fusion missing-parent gevol" "No such path /nonexistent-parent/x"
wire fusion/run.sh --gevol=
check_exit "fusion empty gevol" "No such path "
wire fusion/run.sh --gevol
check_exit "fusion trailing --gevol" "No such path "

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
wire server/run.sh --gevol="$TMP/g2" --admin_password_file "$PW" --entrypoint=1
check_log "server detached, --entrypoint=1 ignored, no host" CALL-docker run -d \
    -v "$TMP/g2/server:/gevol/server" \
    -v "$PW:/run/secrets/gee_admin_password:ro" -v "$TMP/g2/data:/var/opt/google/pgsql/data" \
    --name servercontainer -p 127.0.0.1:8081:80 geeserver:v1
wire server/run.sh --gevol=/nonexistent-parent/x --admin_password_file="$PW"
check_exit "server missing-parent gevol" "No such path /nonexistent-parent/x"

# geeBuild/build.sh: relative sourcing from a foreign directory
wire geeBuild/build.sh --tag v2
check_log "build.sh, --tag v2" CALL-docker build --rm --build-arg TAG=v2 -t geebuild:v1 -f Dockerfile .
wire geeBuild/build.sh
check_log "build.sh, no tag adds no argument" CALL-docker build --rm -t geebuild:v1 -f Dockerfile .
wire geeBuild/build.sh --tag "a b"
check_log "build.sh, tag with a space is one argument" CALL-docker build --rm --build-arg "TAG=a b" -t geebuild:v1 -f Dockerfile .

# run_chain <args...>: runs runChain.sh from the repo root with the stubs, logging every docker call.
run_chain() {
    : >"$LOG"
    (cd "$ROOT" && PATH="$TMP/stubs:$PATH" bash runChain.sh "$@" >/dev/null 2>&1) || fail "runChain.sh $* exited $?"
}

# has_call <docker args...>: the log holds one docker call with exactly these arguments, one per line.
has_call() {
    local want
    want=$'\n'"$(printf '%s\n' CALL-docker "$@")"$'\n'
    [[ $'\n'"$(cat "$LOG")"$'\n' == *"$want"* ]] || fail "no docker call [$*] in log"$'\n'"$(cat "$LOG")"
}

# build_count <name> <want>: number of docker build calls in the log.
build_count() {
    local got
    got=$(grep -c '^build$' "$LOG" || true)
    [ "$got" -eq "$2" ] || fail "$1: want $2 docker build calls, got $got"
}

# runChain.sh: the docker build argument lists (its other docker calls are logged as well)
run_chain --tag=v2 --test --tutorial
build_count "runChain --tag=v2 --test --tutorial" 5
has_call build --rm --build-arg TAG=v2 -t geebuild:v1 -f Dockerfile .
has_call build --rm --target test -t geetest:v1 --build-arg TAG=v2 ../geeBuild
has_call build --rm --no-cache -t fusiontutorial:v1 -f Dockerfile .
echo "ok: runChain.sh --tag=v2 --test --tutorial docker build argument lists"

run_chain --tag v2 --test
build_count "runChain --tag v2 --test" 4
has_call build --rm --build-arg TAG=v2 -t geebuild:v1 -f Dockerfile .
has_call build --rm --target test -t geetest:v1 --build-arg TAG=v2 ../geeBuild
echo "ok: runChain.sh --tag v2 --test"

run_chain --test
has_call build --rm -t geebuild:v1 -f Dockerfile .
has_call build --rm --target test -t geetest:v1 ../geeBuild
echo "ok: runChain.sh --test, no tag adds no argument"

run_chain --tag "a b" --test
has_call build --rm --build-arg "TAG=a b" -t geebuild:v1 -f Dockerfile .
has_call build --rm --target test -t geetest:v1 --build-arg "TAG=a b" ../geeBuild
echo "ok: runChain.sh --tag with a space is one argument"

echo "all args tests passed"
