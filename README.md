# RV32Wolf: From RTL to 3D Gaming

一顆從零設計的 RISC-V RV32I 單週期 CPU（SystemVerilog），搭配自行開發的 Rust RISC-V Emulator。
同一份裸機遊戲執行檔（Lode's Raycaster）同時在兩套系統上執行，並以逐條 commit trace 差分比對，驗證 CPU 的正確性。

- 規格：[docs/spec.md](docs/spec.md)（唯一規格來源，修改需雙方同意）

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

## 協作規則

- `main` 為受保護分支，只能透過 PR 合併。
- 分支命名：硬體 `hw/...`、軟體 `sw/...`、規格 `spec/...`。
- 新功能必須附帶測試；合併前必須跑過相關測試。

## 第三方程式碼

- `third_party/lodev_raycaster/`：Lode Vandevenne 的 raycasting 教學程式，BSD 風格 2-clause 授權，Copyright (c) 2004-2021 Lode Vandevenne。
