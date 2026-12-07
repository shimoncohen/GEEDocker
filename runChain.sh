#!/bin/bash

function runIfImageDoesNotExists {

    local IMAGE_NAME=$1
    # Check if image does not exists
    if [[ "$(docker images -q "$IMAGE_NAME" 2>/dev/null)" == "" ]]; then
        # Run given command
        "${@:2}"
    fi
}

# Default values of arguments
BUILD_TAG=""
tag_args=()
tag_build_args=()
SHOULD_TEST=0
INSTALL_TUTORIAL=0

# Must be sourced before the first cd below: the path is relative to this script.
source "$(dirname "${BASH_SOURCE[0]}")/lib/args.sh"
parse_args tag:BUILD_TAG:value test:SHOULD_TEST:bool tutorial:INSTALL_TUTORIAL:bool -- "$@"

# Check if a build tag was given
if [ -n "$BUILD_TAG" ]; then
    tag_args=(--tag "$BUILD_TAG")
    tag_build_args=(--build-arg "TAG=$BUILD_TAG")
fi

# Build google earth enterprise
cd geeBuild && runIfImageDoesNotExists geebuild:v1 bash build.sh "${tag_args[@]}"

# Run tests
if [ "$SHOULD_TEST" -eq 1 ]; then
    cd ../geeTest && bash run.sh "${tag_build_args[@]}"
fi

# Install server
cd ../server && runIfImageDoesNotExists geeserver:v1 bash install.sh

# Install fusion
cd ../fusion && runIfImageDoesNotExists geefusion:v1 bash install.sh

# Check if should install tutorial files
if [ "$INSTALL_TUTORIAL" -eq 1 ]; then
    # Download tutorial files to fusion
    cd tutorial && runIfImageDoesNotExists fusiontutorial:v1 bash install.sh
fi
