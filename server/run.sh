#!/bin/bash

# Default values of arguments
GEVOL="/gevol"
ENTERYPOINT=0
HOST=""
ADMIN_PASSWORD_FILE=""

source "$(dirname "${BASH_SOURCE[0]}")/../lib/args.sh"
parse_args gevol:GEVOL:path entrypoint:ENTERYPOINT:bool host:HOST:value admin_password_file:ADMIN_PASSWORD_FILE:value -- "$@"

PGVOL="-v $GEVOL/data:/var/opt/google/pgsql/data"

if [ ! -d "$GEVOL" ]; then
    echo "No such path $GEVOL" && exit 1
fi

if [ ! -s "$ADMIN_PASSWORD_FILE" ]; then
    echo "--admin_password_file <path> is required: a file holding the server admin password" && exit 1
fi
ADMIN_PASSWORD_FILE=$(realpath "$ADMIN_PASSWORD_FILE")

ATTACH_DOCKER_FLAG="-d"
ATTACH_HOST_FLAG=""

docker_command_str="docker run \
    %s \
    %s \
    -v $GEVOL/server:/gevol/server \
    -v /tmp/.X11-unix:/tmp/.X11-unix \
    -v $ADMIN_PASSWORD_FILE:/run/secrets/gee_admin_password:ro \
    %s \
    --name servercontainer \
    -p 127.0.0.1:8081:80 \
    geeserver:v1"

docker_command=$(printf "$docker_command_str" "$ATTACH_DOCKER_FLAG" "$ATTACH_HOST_FLAG" "")

# If pgdata isn't present, then copy the initial files
if [ ! -d "$GEVOL/data" ]; then
    $docker_command
    sudo docker cp servercontainer:/var/opt/google/pgsql/data "$GEVOL/data"
    docker rm -f servercontainer
fi

# Edit entrypoint if requested
if [ "$ENTERYPOINT" -eq 1 ]; then
    ATTACH_DOCKER_FLAG="--entrypoint /bin/bash -it"
fi

# Edit host if requested
if [ ! -z "$HOST" ]; then
    ATTACH_HOST_FLAG="-h $HOST"
fi

docker_command=$(printf "$docker_command_str" "$ATTACH_DOCKER_FLAG" "$ATTACH_HOST_FLAG" "$PGVOL")
$docker_command
