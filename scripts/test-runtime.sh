#!/usr/bin/env bash
# Install a built toolchain tarball into a clean image (by default
# python:3.9-slim-bookworm) and run check.sh there. This catches missing
# runtime libraries.
#
# usage: scripts/test-runtime.sh <toolchain tarball> [image]
#   e.g. out/m68k-unknown-linux-gnu-gcc-10.5.0-x86_64-linux.tar.xz
set -euo pipefail

TARBALL=$(realpath "${1:?usage: test-runtime.sh <toolchain tarball> [image]}")
IMAGE=${2:-python:3.9-slim-bookworm}
REPO=$(cd "$(dirname "$0")/.." && pwd)

# Run on the tarball's host architecture (emulated if it isn't this machine's).
case "$TARBALL" in
    *-x86_64-linux.tar.xz) PLATFORM=linux/amd64 ;;
    *-aarch64-linux.tar.xz) PLATFORM=linux/arm64 ;;
    *) echo "error: can't tell the host architecture of $TARBALL" >&2; exit 1 ;;
esac

docker run --rm --platform "$PLATFORM" \
    -v "$TARBALL:/toolchain.tar.xz:ro" \
    -v "$REPO/scripts:/checks/scripts:ro" \
    "$IMAGE" bash -euc '
        apt-get update -qq
        # xz-utils to extract; qemu-user only to run the test programs.
        apt-get install -y -qq --no-install-recommends xz-utils qemu-user > /dev/null
        mkdir -p /opt/rbs/toolchain
        tar -C /opt/rbs/toolchain -xJf /toolchain.tar.xz
        /checks/scripts/check.sh /opt/rbs/toolchain/m68k-unknown-linux-gnu
    '
