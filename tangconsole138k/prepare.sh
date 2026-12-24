#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
veryl build
cd tangconsole138k
riscv64-unknown-elf-gcc -march=rv64i_zicsr -mabi=lp64 -nostdlib -Ttext=0x1000 led.S -o led.elf
riscv64-unknown-elf-objcopy -O binary -j .text led.elf led.bin
python3 ../test/bin2hex.py 8 led.bin > led.hex
{ echo '`define TANG_CONSOLE'; cat ../target/eei.sv; } > eei.sv
