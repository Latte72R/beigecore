#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
veryl build
cd tangconsole138k
for rom in led uart; do
    riscv64-unknown-elf-gcc -march=rv64i_zicsr -mabi=lp64 -nostdlib -Ttext=0x1000 ${rom}.S -o ${rom}.elf
    riscv64-unknown-elf-objcopy -O binary -j .text ${rom}.elf ${rom}.bin
    python3 ../test/bin2hex.py 8 ${rom}.bin > ${rom}.hex
done
{ echo '`define TANG_CONSOLE'; cat ../target/eei.sv; } > eei.sv
