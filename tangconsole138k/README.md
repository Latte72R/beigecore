# Tang Console 138K で BeigeCore を動かす

PMOD0 に PMOD-LEDx8 を接続する。内蔵 OSC は公称 2.1 MHz。
起動時に 8 クロックのリセットをかけ、0x1000 から `led.S` を実行する。
プログラムは mcycle のビット 21〜19 で LED を選び、CSR 0x800 に書き込む。
PMOD-LEDx8 は Low で点灯するため、出力を反転して L1 から L8 まで 1 個ずつ点灯する。
約 0.25 秒で次の LED に移り、約 2 秒で一周する。

FPGA と通常のシミュレーションで、分岐予測器は 256 エントリ、BTB は 64 エントリ。
この構成の RAM は 0x80000000 から 8 KiB。上位アドレスは折り返す。
外部 DRAM と物理 UART は未接続。通常のシミュレーションは従来の 8 MiB を使う。

## ビルド

リポジトリのルートから WSL で実行する。Windows 側の Z ドライブに WSL のルートを割り当てている。
場所を変えた場合は `console.sv` の ROM パスも合わせる。

```bash
bash tangconsole138k/prepare.sh
/mnt/c/Gowin/Gowin_V1.9.12.03_x64/IDE/bin/gw_sh.exe Z:/home/latte/beigecore/tangconsole138k/build.tcl
```

Veryl またはアセンブリを変更したら両方のコマンドを再実行する。
CLI では Run Timing Driven を ON にする。GUI でも Place & Route の Route で Run Timing Driven を ON にする。
GUI では生成された `tangconsole138k.gprj` を開き、トップを `console`、言語を SystemVerilog 2017 にする。
Gowin Programmer で `impl/pnr/tangconsole138k.fs` を SRAM Program する。
この PC では USB Debugger A の location 289 で JTAG を認識した。
USB ポートを変更した場合は再スキャンする。

## シミュレーション

prepare.sh の実行後、このディレクトリから実行する。

```bash
verilator --binary -j 6 --timing -Wno-fatal -DSYNTHESIS -DTANG_CONSOLE \
  --top-module tb -f ../core.f console.sv tb.sv
./obj_dir/Vtb
```
