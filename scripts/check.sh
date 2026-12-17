#!/usr/bin/env bash
# Check an installed m68k-unknown-linux-gnu toolchain. Needs only bash and the
# toolchain, so it can run both in the build container and in a clean runtime
# image. Programs are run with qemu-m68k when it is installed.
#
# usage: check.sh <toolchain prefix>
set -euo pipefail

PREFIX=${1:?usage: check.sh <toolchain prefix>}
T=$PREFIX/bin/m68k-unknown-linux-gnu
SYSROOT=$("$T-gcc" -print-sysroot)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"
failures=0

pass() { printf 'ok    %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; failures=$((failures + 1)); }

"$T-gcc" --version | head -1
"$T-ld" --version | head -1

# 1. Versions and tools.
v=$("$T-gcc" -dumpfullversion)
if [[ "$v" == 10.5.0 ]]; then
    pass "gcc version $v"
else
    fail "gcc version is $v, expected 10.5.0"
fi

for tool in gcc g++ cpp as ld objdump objcopy readelf nm strip ar; do
    if [[ -x "$T-$tool" ]]; then
        pass "$tool present"
    else
        fail "$tool missing"
    fi
done

if [[ -d "$PREFIX/lib" && -f "$SYSROOT/usr/include/stdio.h" ]]; then
    pass "sysroot with glibc headers: ${SYSROOT#"$PREFIX"/}"
else
    fail "no glibc sysroot at $SYSROOT"
fi

cat > hello.c <<'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(void) {
    volatile double a = 1.5, b = 2.25;
    char *p = malloc(32);
    snprintf(p, 32, "%d %ld", (int)(a * b * 100), 123456789L);
    printf("hello %s\n", p);
    int empty = strcmp(p, "") == 0;
    free(p);
    return empty;
}
EOF

cat > hello.cpp <<'EOF'
#include <cstdio>
#include <stdexcept>
#include <string>
#include <vector>
int main() {
    std::vector<std::string> v{"hello", "c++"};
    try {
        throw std::runtime_error(v[0] + " " + v[1]);
    } catch (const std::exception &e) {
        std::printf("%s\n", e.what());
    }
    return 0;
}
EOF

QEMU=$(command -v qemu-m68k || command -v qemu-m68k-static || true)

run() {  # $1: description, $2: elf, $3: expected output
    if [[ -z "$QEMU" ]]; then
        return
    fi
    local out
    if out=$(timeout 60 "$QEMU" -L "$SYSROOT" "$2" 2>&1) && [[ "$out" == "$3" ]]; then
        pass "$1: runs on qemu-m68k"
    else
        fail "$1: qemu-m68k output '$out', expected '$3'"
    fi
}

build_and_run() {  # $1: description, $2: compiler, $3: source, $4: expected, rest: flags
    local desc=$1 cc=$2 src=$3 expected=$4
    shift 4
    if "$cc" "$@" -O2 "$src" -o prog.elf 2> err; then
        pass "$desc: compiles and links"
        run "$desc" prog.elf "$expected"
    else
        fail "$desc: build failed"; head -5 err
    fi
}

# 2. Hosted C and C++ programs against glibc, dynamic and static.
build_and_run "C   (dynamic)" "$T-gcc" hello.c "hello 337 123456789"
build_and_run "C   (static)"  "$T-gcc" hello.c "hello 337 123456789" -static
build_and_run "C++ (dynamic)" "$T-g++" hello.cpp "hello c++"
build_and_run "C++ (static)"  "$T-g++" hello.cpp "hello c++" -static
[[ -n "$QEMU" ]] || echo "note: qemu-m68k not installed, programs were not run"

"$T-gcc" -O2 hello.c -o prog.elf
if grep -q 'MC68000' <<< "$("$T-readelf" -h prog.elf)"; then
    pass "links produce m68k ELF"
else
    fail "unexpected ELF machine: $("$T-readelf" -h prog.elf | grep Machine)"
fi

# 3. Freestanding code for other CPUs of the family (-c, -msoft-float,
#    -nostdlib, a linker script), as for bare-metal firmware.
cat > patch.c <<'EOF'
int counter;
int add(int a, int b) { counter++; return a + b; }
EOF
cat > patch.ld <<'EOF'
MEMORY { rom (rx) : ORIGIN = 0x10000, LENGTH = 0x1000
         ram (rw) : ORIGIN = 0x20000, LENGTH = 0x1000 }
SECTIONS { .text : { *(.text*) } > rom
           .bss  : { *(.bss*) *(COMMON) } > ram }
EOF
for cpu in 68000 68020 68040 cpu32 5206e 5475; do
    if "$T-gcc" -mcpu=$cpu -msoft-float -ffreestanding -fno-pic -Os -c patch.c -o patch.o 2> err \
       && "$T-ld" -T patch.ld -nostdlib --no-dynamic-linker patch.o -o patch.elf 2>> err \
       && "$T-objdump" -d patch.elf | grep -q '<add>:'; then
        pass "freestanding -mcpu=$cpu: compiles, links, disassembles"
    else
        fail "freestanding -mcpu=$cpu"; head -5 err
    fi
done

printf '\t.text\n\tmove.l %%d0,%%d1\n\tmoveq #1,%%d0\n\trts\n' > asm.s
if "$T-as" -m68000 asm.s -o asm.o && "$T-objdump" -d asm.o | grep -q 'moveq'; then
    pass "assembler (-m68000)"
else
    fail "assembler (-m68000)"
fi

# 4. LTO goes through the linker plugin.
if "$T-gcc" -flto -O2 hello.c -o lto.elf 2> err; then
    pass "LTO build links"
else
    fail "LTO build failed"; cat err
fi

echo
if (( failures )); then
    echo "$failures check(s) failed"
    exit 1
fi
echo "all checks passed"
