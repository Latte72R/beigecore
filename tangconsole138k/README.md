# Tang Console 138K で BeigeCore を動かす

## 現在の動作状況

Tang Console 138K（`GW5AST-LV138PG484AC1/I0`、Device Version B）上で
BeigeCore が起動 ROM のプログラムを実行し、PMOD0 の LED を切り替えるところまで実機で確認した。

- **LED** — 初回の実機確認で点灯極性と各ペアの順序が逆だと分かり、
  [出力の極性](console.sv)と[ピン割り当て](src/tangconsole138k.cst)を修正した。
  Verilator で一周分の点灯順を確認し、10.5 MHz 版を実機の SRAM に書き込んで LED の動作を確認した。
- **UART** — [uart.S](uart.S) が UART16550 をポーリングし、英小文字を大文字に変換して返す（[#48](https://github.com/Latte72R/beigecore/issues/48)）。
  26.25 MHz 版を SRAM に書き込み、全 256 値の照合に 3 回連続で成功した。
- **vertos** — RAM 8 MiB の Verilator 環境でシェル起動から `poweroff` まで確認した。
  FPGA 版の内部 RAM は `0x80000000` から 8 KiB で、上位アドレスは折り返す。
  外部 DRAM は未接続のため、現行の vertos のメモリ配置をそのまま使えない。

### LED の動作

PMOD0 に PMOD-LEDx8 を接続する。内蔵 OSC（公称 210 MHz を 8 分周して 26.25 MHz）で起動後 8 クロックはリセットを保持する。
その後、CPU が `0x1000` から起動 ROM を実行し、`mcycle` のビット 21〜19 で選んだ LED に対応する
1 ビットだけを立てて CSR `0x800` に書き込む。PMOD-LEDx8 は Low で点灯するため、出力を反転する。
期待する動作は L1 → L2 → … → L8 → L1 の順で約 0.02 秒ごとに 1 個だけが点灯し、約 0.16 秒で一周すること。

## FPGA 資源とタイミング

### 26.25 MHz 版（現在の構成）

Gowin V1.9.12.03、Run Timing Driven **ON**、Place Option 3、Route Option 2 で 1 回測定した。
配置前の Fmax は 33.776 MHz、配置配線後は 26.269 MHz で、26.25 MHz の制約に対する Setup・Hold 違反はともに 0 件。
Setup WNS は +0.027 ns しかない。RTL を変更したら `impl/pnr/tangconsole138k.tr` で違反数を確認する。
prepare.sh の開始から gw_sh.exe の終了まで 33 分 49 秒（配置 14 分 02 秒、配線 14 分 00 秒）。ほかの配置配線と並行して実行した。

| 資源 | 使用数 / 総数 | 使用率 |
|---|---:|---:|
| Logic（58,511 LUT + 3,940 ALU） | 62,451 / 138,240 | 46% |
| FF | 17,573 / 139,095 | 13% |
| CLS | 39,693 / 69,120 | 58% |
| BSRAM | 16 / 340 | 5% |

分岐予測ミスの訂正先を保存せず、同じサイクルでフェッチに渡す案は、配置配線後 21.628 MHz で 26.25 MHz に届かなかった。
発行キューの `ready` を前サイクルで求めない案は、1 時間以内に配線が終わらなかった。

### 10.5 MHz 版（最適化前）

UART 版は 10.5 MHz で Setup・Hold 違反ともに 0 件、解析上の Fmax は 13.487 MHz。
Logic 72,493、FF 22,395、CLS 46,517、BSRAM 16 個を使用した。

UART 接続前の LED 修正版の配置配線結果（Gowin V1.9.12.03、Run Timing Driven **ON**）。
10.5 MHz の制約で Setup・Hold 違反はともに 0 件。タイミング解析上の Fmax は 14.707 MHz。

| 資源 | 使用数 / 総数 | 使用率 |
|---|---:|---:|
| Logic（68,427 LUT + 4,013 ALU） | 72,440 / 138,240 | 52.4% |
| FF | 22,284 / 139,095 | 16.0% |
| CLS | 46,357 / 69,120 | 67.1% |
| BSRAM | 8 / 340 | 2.4% |
| I/O | 8 / 297 | 2.7% |

### 分岐予測器と配線時間

現在は FPGA・通常シミュレーションともに Bimodal Predictor を 256 エントリ、BTB を 32 エントリにしている。
分岐予測器を 4,096 から 256 エントリに縮小すると、予測器単体の LUT は 19,364 から 1,197 に減った。
Verilator で同じ vertos イメージを起動したとき、シェル表示までのサイクル数は 6,436,496 から 6,445,331 に増えた（+0.14%）。

LED 修正前の回路で Place Option 3、Route Option 2 に固定して比較した。配線時間に合成・配置は含まない。

| 予測表のエントリ数 | Run Timing Driven | 配線時間 | 解析上の Fmax |
|---:|:---:|---:|---:|
| 4,096 | ON | 58 分 44 秒で中断 | 未取得 |
| 4,096 | OFF | 59 分以上経過後に中断 | 未取得 |
| 256 | ON | 8 分 06 秒 | 13.440 MHz |
| 256 | OFF | 3 分 55 秒 | 11.939 MHz |

256 エントリでは両設定で配線が完了し、Fmax が高かった **ON** を現在の [build.tcl](build.tcl) で採用した。
予測表の BSRAM 化は [#60](https://github.com/Latte72R/beigecore/issues/60) で検討中。

## ビルド

リポジトリのルートから WSL で実行する。Windows 側の Z ドライブに WSL のルートを割り当てている。
場所を変えた場合は `console.sv` の ROM パスも合わせる。

```bash
bash tangconsole138k/prepare.sh
/mnt/c/Gowin/Gowin_V1.9.12.03_x64/IDE/bin/gw_sh.exe Z:/home/latte/beigecore/tangconsole138k/build.tcl
```

Veryl またはアセンブリを変更したら両方のコマンドを再実行する。
CLI では Run Timing Driven を ON にする。GUI でも Place & Route の Route で Run Timing Driven を ON にする。
GUI でビルドする場合は `prepare.sh` の実行後に [tangconsole138k.gprj](tangconsole138k.gprj) を開き、
トップを `console`、言語を SystemVerilog 2017 にして Place & Route を実行する。

## 実機への書き込み

1. PC と DEBUG/OTG を USB で接続し、Gowin Programmer で Scan Device を実行する。
2. USB Debugger A が複数表示されたら、JTAG で FPGA（ID `0x0001081B`）を検出できる方を選ぶ。
   検証環境では location 290 で書き込みが 0% のまま進まず、289 で成功した。番号は USB ポートによって変わる。
3. `impl/pnr/tangconsole138k.fs` を指定し、SRAM Program を実行する。Flash の内容は変わらず、電源を切ると SRAM の内容は消える。

## UART の実機テスト

既定の ROM は `uart.hex`。基板の USB-UART（FPGA 側 TX は U15、RX は V14）を
115200 bps、8N1、フロー制御なし、ローカルエコーなしで開く。起動時に一度だけ `>` を出力する。
`az!` と入力すると `AZ!` が返る。英小文字以外は受信したバイトをそのまま返す。

全 256 値を順に送って応答を照合するには、端末を閉じて Windows PowerShell から実行する。
`COM5` は USB Serial Converter B に対応するポート名に合わせる。

```powershell
.\test_uart.ps1 -Port COM5
```

既定では 64 バイト送るごとに全応答を待つ。COM5 で全 256 値の照合に 3 回連続で成功した。
実機では次のブロックを送る前に応答を待つ。64 バイトずつでも待たずに連続送信すると欠落する場合がある。

### 一括送信時の欠落（COM5、115200 bps）

`-BlockSize 256` では先頭 32 バイトと末尾 34 バイトだけが返った。
CPU を含むシミュレーションでは 256 バイト連続で成功した。
実機で CPU と UART16550 を外し、受信直後に同じバイトを返す一時的な診断回路でも再現した。

| PC の一括送信数 | FPGA の受信数 | TX が受け付けた数 | PC の受信数 |
|---:|---:|---:|---:|
| 66 | 66 | 66 | 66 |
| 67 | 67 | 67 | 66 |
| 128 | 128 | 128 | 66 |
| 256 | 256 | 256 | 66 |

受信終了から約 20 ms 後に FPGA が別途送った 256 バイトは全数一致した。
同時送受信中の TX 受付後から PC 受信までに欠落が起きている。
TX ピンの波形は未測定で、基板の USB-UART と PC 側のどちらで失われるかは未確定。

## シミュレーション

prepare.sh の実行後、このディレクトリから実行する。

```bash
verilator --binary -j 6 --timing -Wno-fatal -DSYNTHESIS -DTANG_CONSOLE \
  --top-module tb -f ../core.f console.sv tb.sv
./obj_dir/Vtb
```

上記は `led.hex` の点灯順テスト。UART 単体の全 256 値の送受信、異常入力、未読データの保持と、
`uart.hex` を使った CPU 経由の応答を確認するには次を実行する。

```bash
verilator --binary -j 6 --timing -Wno-fatal -DSYNTHESIS -DTANG_CONSOLE \
  --top-module tb_uart -f ../core.f console.sv tb.sv tb_uart.sv
./obj_dir/Vtb_uart
```
