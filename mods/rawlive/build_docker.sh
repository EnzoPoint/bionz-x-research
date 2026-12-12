#!/bin/bash
# Offline build of RawLive V71.3 in the mlv2-build:24.04 image (no network). From anywhere:
#   bash mods/rawlive/build_docker.sh
# The inputs go into the container as a tar stream and out/ comes back the same way, so the checkout does not
# have to be in a folder Docker Desktop shares. Then compare out/SHA256SUMS with README.md ("Rebuild").
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
rm -rf "$HERE/out"
tar -C "$ROOT" --no-xattrs -cf - --exclude='__pycache__' --exclude='mods/rawlive/out' \
    mods/rawlive tools/research tools/native_camera/mlv2 |
  docker run --rm -i --network none -e PYTHONDONTWRITEBYTECODE=1 mlv2-build:24.04 bash -c '
    set -euo pipefail
    mkdir -p /bx && tar -C /bx -xf -
    cp -R /bx/mods/rawlive /w
    cd /w && bash build.sh >&2
    tar -C /w -cf - out' |
  tar -C "$HERE" -xf -
