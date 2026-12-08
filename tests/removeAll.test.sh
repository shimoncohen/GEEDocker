#!/bin/bash
# Exercises removeAll.sh from different working directories against a fake
# `docker` bash function (exported so the bash subprocesses inherit it). No
# real docker calls are made.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

export DOCKER_LOG
DOCKER_LOG="$(mktemp)"
WORK="$(mktemp -d)"
trap 'rm -rf "$DOCKER_LOG" "$WORK"' EXIT

docker() {
	case "$1" in
		rm)
			shift
			echo "rm $*" >>"$DOCKER_LOG"
			;;
		image)
			if [[ "$*" == *" -q "* ]]; then
				local ref="${*: -1}"
				echo "ls -q $ref" >>"$DOCKER_LOG"
				case "$ref" in
					geeserver | geefusion | fusiontutorial | geefusion-ssh | geetest | geebuild) echo "id-$ref" ;;
					*) ;;
				esac
			fi
			;;
		rmi)
			shift
			echo "rmi argc=$# args=$*" >>"$DOCKER_LOG"
			;;
		*)
			echo "fake docker: unhandled command: $*" >&2
			return 1
			;;
	esac
}
export -f docker

failures=0

fail() {
	echo "FAIL: $1"
	failures=$((failures + 1))
}

assert_eq() {
	local actual="$1" expected="$2" desc="$3"
	if [[ "$actual" != "$expected" ]]; then
		fail "$desc: expected '$expected', got '$actual'"
	fi
}

EXPECTED="rm -f servercontainer
rm -f fusioncontainer"
for name in geeserver geefusion fusiontutorial geefusion-ssh geetest geebuild; do
	EXPECTED+=$'\n'"ls -q $name"$'\n'"rmi argc=1 args=id-$name"
done

# Runs removeAll.sh from directory $1 as `bash $2`.
run_remove_all() {
	: >"$DOCKER_LOG"
	OUTPUT=$(cd "$1" && bash "$2" 2>&1)
	STATUS=$?
	LOG=$(<"$DOCKER_LOG")
}

# Case 1: unrelated directory, absolute path.
run_remove_all "$WORK" "$REPO_DIR/removeAll.sh"
assert_eq "$STATUS" "0" "case 1 exit status"
assert_eq "$LOG" "$EXPECTED" "case 1 docker calls (from unrelated dir)"

# Case 2: repo root, bare relative path.
run_remove_all "$REPO_DIR" "removeAll.sh"
assert_eq "$STATUS" "0" "case 2 exit status"
assert_eq "$LOG" "$EXPECTED" "case 2 docker calls (from repo root)"

# Case 3: parent of the repo, relative path through the repo folder.
run_remove_all "$(dirname "$REPO_DIR")" "$(basename "$REPO_DIR")/removeAll.sh"
assert_eq "$STATUS" "0" "case 3 exit status"
assert_eq "$LOG" "$EXPECTED" "case 3 docker calls (from parent dir)"

if [[ "$failures" -eq 0 ]]; then
	echo "All removeAll.sh tests passed."
	exit 0
else
	echo "$failures test(s) failed."
	exit 1
fi
