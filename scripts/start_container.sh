#!/bin/bash

script_dir=$(dirname -- "$(readlink -nf $0)";)
source "$script_dir/headers.sh"

function stop_container {
    docker kill vivado > /dev/null 2>&1
    echo "Stopped Docker container"
    exit 0
}
trap 'stop_container' INT

# Abort early if Docker is not running
if ! docker info >/dev/null 2>&1; then
    error "Docker is not running. Start Docker Desktop and try again."
    exit 1
fi

# Optional: additional project folders to mount, e.g.
#   ./scripts/start_container.sh ~/fpga/my_project
# Each folder is mounted at /projects/<folder name> inside the container.
extra_mounts=()
for dir in "$@"; do
    if [ ! -d "$dir" ]; then
        error "Not a directory: $dir"
        exit 1
    fi
    abs_dir=$(cd "$dir" && pwd)
    name=$(basename "$abs_dir")
    extra_mounts+=(--mount "type=bind,source=$abs_dir,target=/projects/$name")
    info "Mounting $abs_dir at /projects/$name"
done

# Start XQuartz if it is not running and wait until it listens on TCP 6000
if ! lsof -nP -iTCP:6000 -sTCP:LISTEN >/dev/null 2>&1; then
    info "Starting XQuartz..."
    open -a XQuartz
    for i in $(seq 1 20); do
        lsof -nP -iTCP:6000 -sTCP:LISTEN >/dev/null 2>&1 && break
        sleep 1
    done
    if ! lsof -nP -iTCP:6000 -sTCP:LISTEN >/dev/null 2>&1; then
        error "XQuartz is not listening on TCP 6000. Enable 'Allow connections from network clients' in XQuartz Settings -> Security and restart XQuartz."
        exit 1
    fi
fi

export DISPLAY=:0
# The X server resets its access list when its last client disconnects. Right after
# a cold start, xhost itself is that client, so the permission is lost again until
# the window manager is running. Repeat until the permission persists.
xhost_ok=false
for i in $(seq 1 20); do
    /opt/X11/bin/xhost + localhost >/dev/null 2>&1
    sleep 1
    if /opt/X11/bin/xhost 2>/dev/null | grep -qi localhost; then
        xhost_ok=true
        break
    fi
done
if ! $xhost_ok; then
    error "Could not allow X11 connections from localhost. Restart XQuartz and try again."
    exit 1
fi

docker run --init --rm --network=host \
    -e DISPLAY=host.docker.internal:0 \
    --name vivado \
    --mount type=bind,source="$script_dir/../",target="/home/user" \
    "${extra_mounts[@]}" \
    --platform linux/amd64 $IMAGE_NAME \
    sudo -H -u user bash scripts/startup.sh &

# monitor vivado container
sleep 10
while [[ $(docker ps) == *vivado* ]]
do
    sleep 1
done
stop_container
