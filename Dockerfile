# Build environment for the m68k-unknown-linux-gnu toolchain.
#
# Debian bookworm (glibc 2.36): the toolchain runs on bookworm and later.
FROM debian:bookworm

# crosstool-NG's build dependencies, plus what the downloads and checks need.
RUN apt-get update && apt-get install -y --no-install-recommends \
        gcc g++ git gperf bison flex texinfo help2man make libncurses5-dev \
        python3-dev autoconf automake libtool libtool-bin gawk patch \
        libstdc++6 rsync \
        curl wget ca-certificates xz-utils bzip2 lbzip2 unzip file \
        qemu-user \
    && rm -rf /var/lib/apt/lists/*

# crosstool-NG, pinned to a commit. Installed
# "local" (run from its own directory); build.sh runs it from /work/build.
ARG CT_NG_COMMIT=6d1d61cbcacc7ce4622ef024490e0cb56881614b
RUN git clone https://github.com/crosstool-ng/crosstool-ng.git /opt/crosstool-ng \
    && cd /opt/crosstool-ng \
    && git checkout --detach "$CT_NG_COMMIT" \
    && ./bootstrap \
    && ./configure --enable-local \
    && make

WORKDIR /work
COPY build.sh /work/
COPY scripts /work/scripts

# Mount a directory on /out to receive the toolchain tarball and the sources.
# Optional mount: /cache to reuse source downloads. Arguments to `docker run`
# select build stages (see build.sh).
ENTRYPOINT ["/work/build.sh"]
