#!/bin/bash

xhost +local:root

# Default values of arguments
GEVOL="/gevol"
ENTERYPOINT=0

source "$(dirname "${BASH_SOURCE[0]}")/../lib/args.sh"
parse_args gevol:GEVOL:path entrypoint:ENTERYPOINT:bool -- "$@"

if [ ! -d "$GEVOL" ]; then
    echo "No such path $GEVOL" && exit 1
fi

if [ "$ENTERYPOINT" -eq 1 ]; then
    docker run --rm -it --entrypoint /bin/bash --env="DISPLAY" -v "$GEVOL/fusion:/gevol/fusion" -v /tmp/.X11-unix:/tmp/.X11-unix:ro --name fusioncontainer geefusion:v1
else
    docker run --rm --env="DISPLAY" -v "$GEVOL/fusion:/gevol/fusion" -v /tmp/.X11-unix:/tmp/.X11-unix:ro --name fusioncontainer geefusion:v1 &
fi
