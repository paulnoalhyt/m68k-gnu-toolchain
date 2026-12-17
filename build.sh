#!/usr/bin/env bash
# Build the m68k-unknown-linux-gnu GNU toolchain (GCC 10.5.0, glibc) with
# crosstool-NG.
#
# Produces, in $OUT_DIR:
#   m68k-unknown-linux-gnu-gcc-<GCC_VERSION>-<arch>-linux.tar.xz  the toolchain
#   sources/   every source tarball used, and crosstool-NG itself (GPL)
#
# The toolchain installs to $PREFIX
# (/opt/rbs/toolchain/m68k-unknown-linux-gnu), but crosstool-NG toolchains
# are relocatable: it can be extracted anywhere.
#
# usage: build.sh              configure, build, package, check
#        build.sh <stage> ...  only these stages (see ALL_STAGES)
set -euo pipefail

GCC_VERSION=10.5.0
TARGET=m68k-unknown-linux-gnu
TOOLCHAIN_ROOT=/opt/rbs/toolchain
PREFIX=$TOOLCHAIN_ROOT/$TARGET
ARCH=$(uname -m)
JOBS=${JOBS:-$(nproc)}

WORK=${WORK:-/work}
CACHE=${CACHE:-/cache}          # optional: reused source downloads
OUT_DIR=${OUT_DIR:-/out}
CT_NG=${CT_NG:-/opt/crosstool-ng}
# crosstool-NG's top directory: .config, build.log and .build/ (sources and
# build trees) go here.
BUILD=$WORK/build

log() { printf '\n==> [%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }

# crosstool-NG's m68k-unknown-linux-gnu sample, with GCC 10.5.0, C and C++,
# installed under /opt/rbs/toolchain. The download settings at the end don't
# change the toolchain: downloads land in $CACHE, and gmp, mpfr and mpc come
# from the GNU mirrors first (their own sites sometimes serve a file that
# fails crosstool-NG's checksum).
configure() {
    log "Configuring crosstool-NG"
    mkdir -p "$BUILD" "$CACHE"
    cd "$BUILD"
    "$CT_NG/ct-ng" $TARGET
    cp .config .config.bak
    sed /^CT_GCC_V_14/d .config.bak |
        sed /^CT_GCC_later_than_14/d |
        sed /^CT_GCC_14_or_later/d |
        sed /^CT_GCC_later_than_13/d |
        sed /^CT_GCC_13_or_later/d |
        sed /^CT_GCC_later_than_12/d |
        sed /^CT_GCC_12_or_later/d |
        sed /^CT_GCC_later_than_11/d |
        sed /^CT_GCC_11_or_later/d |
        sed /^CT_PREFIX_DIR/d |
        sed /^CT_GCC_VERSION/d |
        sed /^CT_LOCAL_TARBALLS_DIR/d |
        sed -E '/^CT_(GMP|MPFR|MPC)_MIRRORS=/d' |
        sed '/^# CT_CC_LANG_CXX is not set/d' > .config
    # shellcheck disable=SC2016  # ${CT_HOST}... is expanded by crosstool-NG
    printf '%s\n' \
        'CT_PREFIX_DIR="/opt/rbs/toolchain/${CT_HOST:+HOST-${CT_HOST}/}${CT_TARGET}"' \
        'CT_GCC_VERSION="10.5.0"' \
        'CT_EXPERIMENTAL=y' \
        'CT_ALLOW_BUILD_AS_ROOT=y' \
        'CT_ALLOW_BUILD_AS_ROOT_SURE=y' \
        'CT_LINUX_PATCH_GLOBAL=y' \
        'CT_BINUTILS_PATCH_GLOBAL=y' \
        'CT_GLIBC_PATCH_GLOBAL=y' \
        'CT_GLIBC_ENABLE_WERROR=y' \
        'CT_GCC_PATCH_GLOBAL=y' \
        'CT_GCC_V_10=y' \
        'CT_GCC_14_or_older=y' \
        'CT_GCC_older_than_14=y' \
        'CT_GCC_13_or_older=y' \
        'CT_GCC_older_than_13=y' \
        'CT_GCC_12_or_older=y' \
        'CT_GCC_older_than_12=y' \
        'CT_GCC_11_or_older=y' \
        'CT_GCC_older_than_11=y' \
        'CT_CC_LANG_OTHERS=""' \
        'CT_CC_LANG_CXX=y' \
        'CT_GETTEXT_PATCH_GLOBAL=y' \
        'CT_GMP_PATCH_GLOBAL=y' \
        'CT_ISL_PATCH_GLOBAL=y' \
        'CT_LIBICONV_PATCH_GLOBAL=y' \
        'CT_MPC_PATCH_GLOBAL=y' \
        'CT_MPFR_PATCH_GLOBAL=y' \
        'CT_NCURSES_PATCH_GLOBAL=y' \
        'CT_ZLIB_PATCH_GLOBAL=y' \
        'CT_ZSTD_PATCH_GLOBAL=y' \
        "CT_LOCAL_TARBALLS_DIR=\"$CACHE\"" \
        'CT_GMP_MIRRORS="$(CT_Mirrors GNU gmp) https://gmplib.org/download/gmp https://gmplib.org/download/gmp/archive"' \
        'CT_MPFR_MIRRORS="$(CT_Mirrors GNU mpfr) https://www.mpfr.org/mpfr-${CT_MPFR_VERSION}"' \
        'CT_MPC_MIRRORS="$(CT_Mirrors GNU mpc) https://www.multiprecision.org/downloads"' \
        >> .config
    grep -E '^CT_(GCC_VERSION|BINUTILS_VERSION|GLIBC_VERSION|LINUX_VERSION|PREFIX_DIR)=' .config
}

# Fetch (and checksum) every source tarball into $CACHE, retrying: a bad
# download fails crosstool-NG's checksum and aborts the build.
download() {
    log "Downloading sources"
    cd "$BUILD"
    cp .config .config.build
    echo 'CT_ONLY_DOWNLOAD=y' >> .config
    local try
    for try in 1 2 3 4; do
        if "$CT_NG/ct-ng" build | sed 's/.*\r//g'; then
            mv .config.build .config
            return
        fi
        log "download attempt $try failed"
        sleep $((try * 30))
    done
    mv .config.build .config
    return 1
}

build() {
    log "Building the toolchain (crosstool-NG)"
    cd "$BUILD"
    # The sed drops the progress bar's carriage-return updates from the log.
    # pipefail (set above) keeps a failed build from looking successful.
    "$CT_NG/ct-ng" build CT_JOBS="$JOBS" | sed 's/.*\r//g'
    # The finished tree is in $PREFIX; the sources and build trees aren't
    # needed any more, except the downloaded tarballs (for package).
    rm -rf "$BUILD/.build/src" "$BUILD/.build/$TARGET"
}

package() {
    log "Packaging"
    mkdir -p "$OUT_DIR/sources"
    local tarball=$OUT_DIR/$TARGET-gcc-$GCC_VERSION-$ARCH-linux.tar.xz
    tar -C "$TOOLCHAIN_ROOT" -cf - "$TARGET" | xz -T0 -6 > "$tarball"
    # The tarballs crosstool-NG used (links into $CACHE), and crosstool-NG.
    cp -L "$BUILD"/.build/tarballs/* "$OUT_DIR/sources/"
    git -C "$CT_NG" archive --format=tar.gz \
        --prefix="crosstool-ng-$(git -C "$CT_NG" rev-parse --short=12 HEAD)/" \
        -o "$OUT_DIR/sources/crosstool-ng-$(git -C "$CT_NG" rev-parse --short=12 HEAD).tar.gz" HEAD
    # The container runs as root; OUT_OWNER=uid:gid hands the files back.
    if [[ -n "${OUT_OWNER:-}" ]]; then
        chown -R "$OUT_OWNER" "$OUT_DIR"
    fi
    ls -la "$OUT_DIR" "$OUT_DIR/sources"
}

run_checks() {
    log "Checking the toolchain"
    "$WORK/scripts/check.sh" "$PREFIX"
}

ALL_STAGES=(configure download build package run_checks)

main() {
    local s
    for s in "${@:-${ALL_STAGES[@]}}"; do
        if ! [[ " ${ALL_STAGES[*]} " == *" $s "* ]]; then
            echo "unknown stage: $s (stages: ${ALL_STAGES[*]})" >&2
            exit 2
        fi
    done
    for s in "${@:-${ALL_STAGES[@]}}"; do
        "$s"
    done
    log "Done"
}

# Sourcing the script (for experiments) defines the stages without running
# them.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
