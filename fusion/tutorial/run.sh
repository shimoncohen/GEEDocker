#!/bin/bash

xhost +local:root

# Default values of arguments
GEVOL="/gevol"
TUTORIAL_SOURCE_VOLUME="/opt/google/share/tutorials/fusion"
ENTERYPOINT=0

source "$(dirname "${BASH_SOURCE[0]}")/../../lib/args.sh"
parse_args gevol:GEVOL:path tutorial_volume:TUTORIAL_SOURCE_VOLUME:path entrypoint:ENTERYPOINT:bool -- "$@"

if [ ! -d "$GEVOL" ]; then
    echo "No such path $GEVOL" && exit 1
fi

if [ ! -d "$TUTORIAL_SOURCE_VOLUME" ]; then
    echo "No such path $TUTORIAL_SOURCE_VOLUME" && exit 1
fi

if [ "$ENTERYPOINT" -eq 1 ]; then
    docker run --rm -it --entrypoint /bin/bash --env="DISPLAY" -v "$GEVOL/fusion:/gevol/fusion" -v "$TUTORIAL_SOURCE_VOLUME:/opt/google/share/tutorials/fusion" -v /tmp/.X11-unix:/tmp/.X11-unix:ro --name fusioncontainer fusiontutorial:v1
else
    docker run --rm -d --env="DISPLAY" -v "$GEVOL/fusion:/gevol/fusion" -v "$TUTORIAL_SOURCE_VOLUME:/opt/google/share/tutorials/fusion" -v /tmp/.X11-unix:/tmp/.X11-unix:ro --name fusioncontainer fusiontutorial:v1 &
fi
