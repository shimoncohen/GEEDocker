#!/bin/bash
# Executes the Dockerfile's own clone step (stub git), so a copy of the awk lookup can't drift from the image's.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export LOG="$TMP/git.log"

fail() { echo "FAIL $1"; exit 1; }

step=$(grep '^RUN .*git clone https://github.com/google/earthenterprise' "$SCRIPT_DIR/Dockerfile" | sed 's/^RUN //')
[ -n "$step" ] || fail "no clone step in geeBuild/Dockerfile"
default=$(sed -n 's/^ARG TAG="\(.*\)"$/\1/p' "$SCRIPT_DIR/Dockerfile")

cat >"$TMP/git" <<'EOF'
#!/bin/bash
case "$1" in
    clone) mkdir -p earthenterprise ;;
    checkout) echo "$2" >"$LOG" ;;
esac
EOF
chmod +x "$TMP/git"

checkout_of() {
    rm -rf "$TMP/work" && mkdir -p "$TMP/work" && cp "$SCRIPT_DIR/gee-commits.txt" "$TMP/work/"
    : >"$LOG"
    (cd "$TMP/work" && TAG=$1 PATH="$TMP:$PATH" sh -c "$step") || fail "step failed for tag $1"
    cat "$LOG"
}

grep -qx "$default [0-9a-f]\{40\}" "$SCRIPT_DIR/gee-commits.txt" || fail "default tag $default has no pinned commit"
while read -r tag sha; do
    [ -n "$tag" ] || continue
    [[ $sha =~ ^[0-9a-f]{40}$ ]] || fail "$tag: not a full commit SHA: $sha"
    [ "$(checkout_of "$tag")" = "$sha" ] || fail "$tag: checks out $(checkout_of "$tag"), want $sha"
    echo "ok: $tag checks out $sha"
done <"$SCRIPT_DIR/gee-commits.txt"
[ "$(checkout_of not-listed)" = not-listed ] || fail "an unlisted tag does not fall back to the tag itself"
echo "ok: an unlisted tag checks out the tag itself"
