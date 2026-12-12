# CLAUDE.md — AI 開發助手共同規範

本專案由兩人分工：硬體負責 `rtl/`，軟體負責 `emulator/`、`runtime/`、`simulator/`、`applications/`。

## 規格

- `docs/spec.md` 是唯一規格來源。實作行為（trace 格式、fault 規則、MMIO、cpu_top 介面）一律以它為準。
- 規格沒寫的地方，以 RISC-V 官方 Unprivileged ISA（RV32I）為準，不以任何一方的實作為準。
- 不要擅自修改 `docs/spec.md` 第二部分（共同規格）或 `rtl/cpu_top.sv` 的 port；需要改時，請提出並等雙方同意。

## 程式規則

- 只修改目前負責人自己的資料夾；需要動到對方的模組時，先詢問。
- 新增功能必須附帶測試；送 PR 前先跑相關測試。
- SystemVerilog：可綜合的寫法，`always_ff` / `always_comb`，送出前通過 `verilator --lint-only -Wall`。
- C 程式使用 `-march=rv32i -mabi=ilp32`，不使用 CSR、FENCE.I、ECALL；結束程式一律寫 Program Exit（`0x10040004`）。
- 不提交密碼、API Key 或其他敏感資訊。

## Git

- 不直接推 `main`；硬體分支 `hw/...`，軟體分支 `sw/...`，規格分支 `spec/...`，經 PR 合併。
