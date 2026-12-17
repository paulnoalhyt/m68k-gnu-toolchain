# GNU toolchain for m68k Linux, built with crosstool-NG

This repo builds the `m68k-unknown-linux-gnu` GNU toolchain (GCC 10.5.0,
binutils 2.43.1, glibc 2.40) with
[crosstool-NG](https://crosstool-ng.github.io/) and publishes the result as
GitHub releases.

## What's in a release

| File | Contents |
| --- | --- |
| `m68k-unknown-linux-gnu-gcc-10.5.0-x86_64-linux.tar.xz` | toolchain for x86-64 Linux hosts |
| `m68k-unknown-linux-gnu-gcc-10.5.0-aarch64-linux.tar.xz` | toolchain for arm64 Linux hosts |
| `crosstool-ng-<commit>.tar.gz` | the crosstool-NG used for the build |
| `binutils-*`, `gcc-*`, `glibc-*`, `linux-*`, `gmp-*`, ... | every source tarball crosstool-NG used |
| `SHA256SUMS` | checksums of all of the above |

The toolchain contains GCC 10.5.0 (C and C++, with LTO), binutils 2.43.1,
glibc 2.40 and the Linux 6.10 kernel headers, with a sysroot. The full
crosstool-NG configuration is installed as
`bin/m68k-unknown-linux-gnu-ct-ng.config`, and the licenses of all components
are in `share/licenses/`.

The archive extracts to `m68k-unknown-linux-gnu/`. It was built for
`/opt/rbs/toolchain/m68k-unknown-linux-gnu`, but you can extract it anywhere.
crosstool-NG makes the tree read-only; `chmod -R u+w` it to delete it.

## Host requirements

Built on Debian bookworm, so it needs glibc 2.36 or later. It needs no
libraries beyond the C runtime.

## Building locally

Needs Docker and about 10 GB of free disk. On a 48-core machine the build
takes about 15 minutes.

```sh
docker build -t m68k-gnu-builder .
mkdir -p out cache
docker run --rm -e OUT_OWNER="$(id -u):$(id -g)" \
    -v "$PWD/out:/out" -v "$PWD/cache:/cache" m68k-gnu-builder
```

- `out/` receives the toolchain tarball and `out/sources/`.
- `cache/` keeps the source downloads between runs. It's optional.
- `JOBS` (default: all CPUs) sets the parallelism: `docker run -e JOBS=8 ...`.
- `docker run ... m68k-gnu-builder <stage> ...` runs only the named stages
  (`configure download build package run_checks`).

The build runs [`scripts/check.sh`](scripts/check.sh) on the result. It checks
the GCC version, builds C and C++ programs against glibc (dynamic and static)
and runs them on `qemu-m68k`, and compiles and links freestanding code for
several CPUs of the family (68000, 68020, 68040, CPU32, ColdFire).

[`scripts/test-runtime.sh`](scripts/test-runtime.sh) `out/<tarball>` runs
`check.sh` against the tarball in a clean `python:3.9-slim-bookworm` container
(CI does this too).

[`build.sh`](build.sh) starts from the `m68k-unknown-linux-gnu` sample of
crosstool-NG commit `6d1d61cbcacc7ce4622ef024490e0cb56881614b` (pinned in the
[`Dockerfile`](Dockerfile)), and sets GCC to 10.5.0 and the prefix to
`/opt/rbs/toolchain`. crosstool-NG checks every download against the checksums
in its own tree. gmp, mpfr and mpc are fetched from the GNU mirrors first
(gmplib.org sometimes serves a file that fails the checksum), and the
`download` stage retries failed downloads before the build starts.

## Licenses

GCC, binutils and the Linux kernel are under the GNU GPL; glibc and the GCC
runtime libraries under the LGPL and the GCC Runtime Library Exception. The
toolchain includes the license texts in `share/licenses/`. Each release
attaches the complete sources it was built from.
