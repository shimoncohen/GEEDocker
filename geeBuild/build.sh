#!/bin/bash

# Default values of arguments
BUILD_TAG=""
build_args=()

source "$(dirname "${BASH_SOURCE[0]}")/../lib/args.sh"
parse_args tag:BUILD_TAG:value -- "$@"

# Check if a build tag was given
if [ -n "$BUILD_TAG" ]; then
    build_args=(--build-arg "TAG=$BUILD_TAG")
fi

docker build --rm "${build_args[@]}" -t geebuild:v1 -f Dockerfile .
