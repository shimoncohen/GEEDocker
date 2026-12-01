#!/bin/bash

# Default values of arguments
BUILD_TAG=""
BUILD_TAG_STRING=""

source "$(dirname "${BASH_SOURCE[0]}")/../lib/args.sh"
parse_args tag:BUILD_TAG:value -- "$@"

# Check if a build tag was given
if [ -n "$BUILD_TAG" ]; then
    BUILD_TAG_STRING="--build-arg TAG=$BUILD_TAG"
fi

docker build --rm $BUILD_TAG_STRING -t geebuild:v1 -f Dockerfile .
