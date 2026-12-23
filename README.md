# beigecore

![](./beigecore.png)

Veryl で実装された，RV64IMA 命令をサポートする RISC-V プロセッサコアです．

## 必要なツール

- [Veryl](https://github.com/veryl-lang/verylup)
- [Verilator](https://github.com/verilator/verilator)
- [RISC-V GNU Toolchain](https://github.com/riscv-collab/riscv-gnu-toolchain)

riscv-tests によるテストと CoreMark によるベンチマークを利用するには以下のコマンドの実行が必要です．

```sh
git submodule update --init --recursive
```

## 使い方

```sh
make build             # Verylソースの整形とビルド
make sim               # Verilatorシミュレータをビルド
make test              # riscv-tests と regression-tests を両方実行
make riscv-tests       # RISC-V 命令セットのテストのみ実行
make regression-tests  # 回帰テストのみ実行
make bench             # CoreMark を実行
make synth             # タイミング・面積レポートを生成
```

Verilator シミュレータの対話実行中に `Ctrl+A` を押し，500 ms 以内に `x` を押すと，ゲストが応答しなくても終了できます．
`Ctrl+A` をもう一度押すと，UART に `0x01` を1バイト送ります．単独の `Ctrl+A` は 500 ms 後に送信します．
`Ctrl+C` はそのままゲストに届きます．

テストの実行には Python 3 と pyelftools が必要です．`make regression-tests` では
[test/regression](test/regression) のゲストを実行し，UART 出力，バス要求，命令の完了とコミットを検査します．
失敗した番号のログは `obj_dir_regression/<番号>.log` に残ります（例：`1.log`）．
割り込みは ACLINT と CSR の単体で確認します．VertOS のブート ROM ソースが `../vertos` にない場合は 47 番のみスキップします．

単独の C プログラムは，次のようにクロスコンパイルして実行できます．

```sh
make debug FILE=test/debug_output.c
```
