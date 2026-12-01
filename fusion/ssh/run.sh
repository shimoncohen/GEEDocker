#!/bin/bash

# Default values of arguments
GEVOL="/gevol"
ENTERYPOINT=0
AUTHORIZED_KEYS=""

source "$(dirname "${BASH_SOURCE[0]}")/../../lib/args.sh"
parse_args gevol:GEVOL:path entrypoint:ENTERYPOINT:bool authorized_keys:AUTHORIZED_KEYS:value -- "$@"

if [ ! -d "$GEVOL" ]; then
    echo "No such path $GEVOL" && exit 1
fi

if [ ! -s "$AUTHORIZED_KEYS" ]; then
    echo "--authorized_keys <path> is required: an SSH public key file for root login" && exit 1
fi
KEYS_MOUNT=(-v "$(realpath "$AUTHORIZED_KEYS"):/run/secrets/authorized_keys:ro")

if [ "$ENTERYPOINT" -eq 1 ]; then
    docker run --rm -it --entrypoint /bin/bash --cap-add DAC_READ_SEARCH -p 127.0.0.1:30022:22 "${KEYS_MOUNT[@]}" -v "$GEVOL/fusion:/gevol/fusion" --name fusioncontainer geefusion-ssh:v1
else
    docker run --rm --cap-add DAC_READ_SEARCH -p 127.0.0.1:30022:22 "${KEYS_MOUNT[@]}" -v "$GEVOL/fusion:/gevol/fusion" --name fusioncontainer geefusion-ssh:v1 &
fi
