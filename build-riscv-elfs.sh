#!/usr/bin/env bash
# Rebuilds the RISC-V test programs in riscv-elf/ from the C sources in test/.
#
# Needs a bare-metal RISC-V GCC whose C library and libgcc are also built for
# plain RV64I (no compressed or other extension instructions), such as the
# xPack riscv-none-elf-gcc toolchain, which ships an rv64i/lp64 multilib.
#
# Usage: ./build-riscv-elfs.sh
# If the tools are not on PATH, give their prefix:
#   RISCV_PREFIX=/path/to/bin/riscv-none-elf- ./build-riscv-elfs.sh
set -e

prefix="${RISCV_PREFIX:-riscv-none-elf-}"
cflags="-march=rv64i -mabi=lp64"
tests="helloworld test_arithmetic test_branch test_syscall quicksort matrixmulti ackermann"

cd "$(dirname "$0")"
mkdir -p riscv-elf
for t in $tests; do
    echo "Building riscv-elf/$t.riscv"
    "${prefix}gcc" $cflags "test/$t.c" test/lib.c -o "riscv-elf/$t.riscv"
    # The debug info only holds file paths from the machine the libraries
    # were built on; the simulator does not use it
    "${prefix}strip" --strip-debug "riscv-elf/$t.riscv"
done
