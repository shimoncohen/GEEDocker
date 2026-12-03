#!/bin/bash
set -e

ASSET_ROOT="/gevol/fusion/assets"
SOURCE_VOLUME="/gevol/fusion/src"
AUTHORIZED_KEYS_FILE="${AUTHORIZED_KEYS_FILE:-/run/secrets/authorized_keys}"

if [ ! -s "$AUTHORIZED_KEYS_FILE" ]; then
    echo "Authorized keys file $AUTHORIZED_KEYS_FILE is missing or empty" >&2
    exit 1
fi
# Copied, not mounted in place: sshd rejects a key file root does not own.
install -d -m 700 /root/.ssh
install -m 600 "$AUTHORIZED_KEYS_FILE" /root/.ssh/authorized_keys

##### handle termination signal #####
# Not `gefusion stop`: it finds the daemons through /proc/<pid>/exe, which root cannot read for
# gefusionuser's processes without CAP_SYS_PTRACE, so it kills nothing.
function cleanup() {
    echo 'Stopping fusion service'
    local name pid
    for name in geresourceprovider gesystemmanager; do
        pid=$(cat "/var/opt/google/run/$name.pid" 2>/dev/null) || continue
        kill -TERM "$pid" 2>/dev/null || continue
        for _ in $(seq 40); do kill -0 "$pid" 2>/dev/null || break; sleep 0.25; done
    done
    kill -TERM "$sshd_pid" 2>/dev/null || true
}

trap 'cleanup' SIGTERM

#####

if [ ! -f "$ASSET_ROOT/.config/volumes.xml" ]; then
    # Create asset root
    /opt/google/bin/geconfigureassetroot --new --noprompt --assetroot $ASSET_ROOT --srcvol $SOURCE_VOLUME
else
    # Configure asset root
    /opt/google/bin/geconfigureassetroot --fixmasterhost --noprompt --assetroot $ASSET_ROOT
fi

# Select asset root
/opt/google/bin/geselectassetroot --noprompt --assetroot $ASSET_ROOT

# Start fusion service
/etc/init.d/gefusion start

# Activate SSH
ssh-keygen -A
# In the background: bash runs a trap only after the foreground command returns.
/usr/sbin/sshd -D &
sshd_pid=$!
wait "$sshd_pid"
