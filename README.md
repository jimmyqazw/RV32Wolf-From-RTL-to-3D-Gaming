# RV32Wolf: From RTL to 3D Gaming

一顆從零設計的 RISC-V RV32I 單週期 CPU（SystemVerilog），搭配自行開發的 Rust RISC-V Emulator。
同一份裸機遊戲執行檔（Lode's Raycaster）同時在兩套系統上執行，並以逐條 commit trace 差分比對，驗證 CPU 的正確性。

- 規格：[docs/spec.md](docs/spec.md)（唯一規格來源，修改需雙方同意）
- CPU 架構：[docs/cpu_architecture.md](docs/cpu_architecture.md)
- CPU 介面（接 Host 用）：[docs/cpu_interface.md](docs/cpu_interface.md)
- 綜合檢查報告：[docs/synthesis_report.md](docs/synthesis_report.md)
- 模擬波形：[docs/waveforms.md](docs/waveforms.md)

![CPU datapath](docs/img/cpu_datapath.svg)

## 資料夾

| 資料夾 | 內容 |
|---|---|
| `rtl/` | SystemVerilog CPU 與 unit testbench |
| `emulator/` | Rust RISC-V Emulator |
| `runtime/` | Bare-metal Runtime、linker script、startup code |
| `simulator/` | Verilator Host（C++） |
| `applications/` | 測試程式與遊戲 |
| `verification/` | 差分測試工具、riscv-tests 環境 |
| `docs/` | 規格與架構文件 |
| `third_party/` | 第三方開源程式碼（各自附授權） |

## 開發環境

Ubuntu 24.04（WSL2）、Verilator 5.x、`riscv64-unknown-elf-gcc`（`-march=rv32i -mabi=ilp32`）、Rust stable、Python 3、GTKWave、Yosys。

## 硬體測試

```bash
git submodule update --init third_party/riscv-tests   # 第一次 clone 後執行一次
cd rtl
make all        # lint + 模組 unit test + CPU 組合語言測試 + 官方 rv32ui
```

| 指令 | 內容 |
|---|---|
| `make lint` | 每個可合成模組跑 `verilator --lint-only -Wall` |
| `make test` | 各模組的 unit testbench（ALU、regfile、imm_gen、decoder、branch、LSU） |
| `make cputest` | `rtl/tests/*.S`：ALU、跳轉、load/store、MMIO、停機、每種 fault |
| `make rv32ui` | 官方 riscv-tests rv32ui（排除 `fence_i`、`ma_data`，見規格 7.4） |
| `make waves` | 跑 `rtl/wave/` 的示範程式，產生 VCD 波形與 `docs/img/wave_*.svg`，並檢查波形中的關鍵數值，見 [docs/waveforms.md](docs/waveforms.md) |
| `make synth` | sv2v + Yosys 綜合檢查：沒有 latch、組合迴路、多重驅動；資源報告，見 [docs/synthesis_report.md](docs/synthesis_report.md) |

`make synth` 需要 [sv2v](https://github.com/zachjs/sv2v)（Ubuntu 套件庫沒有）：從 GitHub release 下載 `sv2v-Linux.zip`，把裡面的 `sv2v` 放到 `~/.local/bin/`。

`verification/run_rv32ui.py` 以命令範本執行，同一套 rv32ui 也能拿來跑 Rust Emulator，例如：
`--cmd "<emulator> {bin} --trace {trace} --headless"`。

## 協作規則

- `main` 為受保護分支，只能透過 PR 合併。
- 分支命名：硬體 `hw/...`、軟體 `sw/...`、規格 `spec/...`。
- 新功能必須附帶測試；合併前必須跑過相關測試。

## 第三方程式碼

- `third_party/lodev_raycaster/`：Lode Vandevenne 的 raycasting 教學程式，BSD 風格 2-clause 授權，Copyright (c) 2004-2021 Lode Vandevenne。
- `third_party/riscv-tests/`（git submodule）：官方 RISC-V 指令測試，BSD 3-clause 授權，Copyright (c) 2012-2015, The Regents of the University of California。我們只使用其測試程式，執行環境換成自己的 `verification/riscv-tests-env/`。
