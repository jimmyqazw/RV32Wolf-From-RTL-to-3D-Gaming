# rv32wolf 專案規格 v1.0

- 狀態：v1.0 定案稿（待雙方簽核後凍結）
- 日期：2026-12-11
- 來源：由 `rv32wolf_spec.txt` 草案整理而成，並補上草案中未定義或有矛盾的地方（見第 0 節）。
- 本檔為專案「唯一」規格來源。凍結後任何修改都要開 PR，並經硬體、軟體雙方同意，同時更新第 20 節的變更紀錄。
- 有疑問時以 RISC-V 官方規格書（Unprivileged ISA, RV32I）為準，不以任何一方的實作為準。

---

## 0. v1.0 決議摘要（相對草案新增或修正的部分）

| 編號 | 問題 | 決議 | 位置 |
|---|---|---|---|
| D1 | 寫 Program Exit 後 CPU 怎麼知道要 halt（MMIO 解碼在 Host） | CPU 內部「只」比對這一個位址：對 `0x10040004` 的 SW 成功（無 fault）即拉起 halt。`cpu_top` 介面不變。 | 11.6、12.3 |
| D2 | trace 中 store 的 mem 欄位格式 | `mem_addr` = 對齊到 word 的位址；`mem_wdata` = 已移到 byte lane、未致能的 lane 補 0；`mem_be` = 4-bit 遮罩的十進位值 | 13.3 |
| D3 | 未對齊跳轉的 fault 記在哪條指令 | 依 RISC-V 官方：記在「發生跳轉的 branch/JAL/JALR 指令」本身，且只在實際跳轉時判斷 | 9.2 |
| D4 | fault 判斷優先順序與 D3 矛盾 | 改為：取指存取錯誤(4) > 非法指令(0) > 未對齊跳轉目標(1) > 未對齊 load/store(2/3) > 資料存取錯誤(4) | 9.3 |
| D5 | HALT 那一行 trace 的格式 | HALT 指令算一次 commit，輸出一行，`next_pc` = 同一個 pc；寫 Exit 的 SW 照實填 mem 三欄 | 13.4 |
| D6 | 「非法指令」的精確定義 | 逐條列出合法編碼，其餘一律非法（含 FENCE.I、所有 CSR、MRET、WFI、全 0、全 1） | 8.3 |
| D7 | load 時 Host 如何判斷 MMIO 寬度 | load 也必須輸出正確的 `dmem_be` | 12.2 |
| D8 | 訊號時序（trace、halt、fault 何時有效） | 全部定義在 12.3 | 12.3 |
| D9 | 預錄鍵盤輸入檔格式 | 以「已 commit 指令數」為時間軸的文字檔 | 14.2 |
| D10 | 畫面一致性如何比對（Level 4） | 每次 Display Control 寫入 1 時輸出 framebuffer dump，用 `cmp` 比對 | 14.3 |
| D11 | 程式映像格式、stack 位置、初始記憶體 | 統一用 raw `.bin` 載入到位址 0；RAM 其餘清 0；`sp = 0x01000000` | 14.1、15 |
| D12 | 官方 riscv-tests 用到 CSR 與 ECALL，無法直接跑 | 自寫 `riscv_test.h`，改用 Program Exit 回報結果；排除 `fence_i`、`ma_data` | 7.4 |
| D13 | Host 結束條件與 exit code | 統一定義在 12.4 | 12.4 |
| D14 | Framebuffer 像素的 byte 順序 | RGB565，little-endian，像素 (x,y) 位於 `0x10000000 + (y*160+x)*2` | 11.1 |

---

# 第一部分　專案概要與分工

## 1. 專案目標

兩名開發者（硬體、軟體各一人）在 14 天內建立一套基於 RISC-V 的簡易電腦系統，並在上面執行開源 3D Raycasting 遊戲。

- 硬體：從零設計一顆 RISC-V CPU（SystemVerilog）。
- 軟體：建立 CPU 模擬器（Rust）、裸機執行環境，以及遊戲移植所需的系統介面。

最終目標：同一份 RISC-V 遊戲執行檔能同時在 (1) SystemVerilog RTL CPU（Verilator）與 (2) Rust RISC-V Emulator 上執行，並逐條比對兩套系統的執行結果，以驗證 CPU 正確。

本專案的重點是處理器設計、系統程式設計、硬體驗證與軟硬體整合，不是開發遊戲。

## 2. 基本規格

| 項目 | 規格 |
|---|---|
| 開發人數 | 2 人 |
| 開發時間 | 14 天 |
| CPU 指令集 | RISC-V RV32I |
| CPU 架構 | Single-Cycle |
| 資料寬度 | 32-bit |
| 硬體語言 | SystemVerilog |
| 軟體語言 | Rust、C、Python |
| 作業系統 | 無（Bare-metal） |
| 硬體模擬 | Verilator |
| 軟體模擬器 | 自行開發的 Rust Emulator |
| 驗證方法 | Differential Testing（commit trace 逐行 diff） |
| 遊戲 | 移植 Lode's Raycasting Tutorial（無貼圖版） |
| 開發環境 | Linux / WSL2（Ubuntu 24.04） |
| 版本控制 | GitHub |
| 實體 FPGA | 第一階段不需要 |

## 3. 分工

**硬體負責人（jimmy）：CPU 本身，以及證明它是對的。** 負責 H1–H5。

**軟體負責人（夥伴）：CPU 所需的軟體環境與獨立參考模型。** 負責 S1–S6。

硬體負責人不需要做：Emulator、編譯環境、runtime、遊戲移植、顯示視窗。

## 4. 硬體工作（H1–H5）

| 編號 | 內容 | 目標 |
|---|---|---|
| H1 CPU 基礎電路 | PC、ALU、Register File（x0 恆為 0）、Immediate Generator | 指令位址管理、資料儲存與運算 |
| H2 解碼與控制 | Instruction Decoder、Control Unit、Branch Unit、JAL/JALR、Write-back | 正確辨識並執行各指令 |
| H3 記憶體存取 | Load/Store Unit、Byte/Half/Word、Sign Extension、Byte Enable、未對齊與非法指令 fault | 讀寫資料、陣列、stack |
| H4 周邊介面 | 驗證 CPU 對 Framebuffer、Keyboard、Timer、Debug、Exit 位址的存取行為 | 位址解碼在 Host；CPU 只發出一般 load/store（唯一例外：Exit，見 D1） |
| H5 整合與驗證 | cpu_top、各模組 unit test、指令測試、Testbench、Verilator 模擬、commit trace、`verilator --lint-only`、Yosys 綜合檢查 | CPU 正確執行所有支援指令，並提供差分測試所需的 trace |

硬體交付：
1. 完整 SystemVerilog CPU 原始碼
2. CPU 架構圖
3. RTL Testbench
4. 指令測試結果
5. 模擬波形
6. CPU 介面文件
7. 可綜合性檢查報告
8. 能執行裸機 C 程式的 RTL CPU
9. README 的硬體部分

## 5. 軟體工作（S1–S6）

| 編號 | 內容 |
|---|---|
| S1 Rust Emulator | PC、Register File、Decoder、Execution、ALU、Branch/Jump、Load/Store、記憶體模型；作為硬體驗證的參考模型 |
| S2 編譯環境 | 使用現成 RISC-V GCC；Linker Script、Startup Code、Binary Loader、Build Scripts。流程：C → GCC → ELF → `.bin` → CPU |
| S3 Bare-metal Runtime | 設定 stack（sp）、BSS 清零、基本記憶體函式、libgcc 軟體乘除法、Debug Output、Program Exit、MMIO 存取函式 |
| S4 虛擬周邊 | RAM、Framebuffer、顯示視窗、鍵盤輸入、虛擬 Timer |
| S5 移植遊戲 | 授權確認、移除 OS 依賴、改用 Framebuffer/Keyboard MMIO、浮點改定點與查表、交叉編譯 |
| S6 差分測試與整合 | Verilator Host Program、RTL trace 讀取、Emulator trace、差分測試框架、隨機指令產生器（進階）、自動化測試腳本 |

軟體交付：Rust Emulator、編譯環境、Bare-metal Runtime、虛擬 RAM 與周邊、圖形顯示與鍵盤輸入程式、移植後的遊戲、Verilator 整合程式、自動化差分測試工具。

---

# 第二部分　硬軟體共同規格（雙方行為必須完全一致）

原則：
- 本部分是「兩邊行為必須一模一樣」的地方。
- 內部模組怎麼切、控制訊號怎麼編碼、datapath 怎麼畫，由各自決定，只要對外行為（本部分定義的介面、trace、MMIO 行為）正確即可。

## 6. 開發環境

| 工具 | 版本或參數 |
|---|---|
| OS | Ubuntu 24.04（WSL2） |
| Verilator | 5.x |
| GCC | `riscv64-unknown-elf-gcc`，參數 `-march=rv32i -mabi=ilp32` |
| Rust | stable |
| Python | 3.x |
| GTKWave | 看波形 |
| Yosys | 綜合檢查 |

C 程式建議的編譯參數：

```
-march=rv32i -mabi=ilp32 -O2 -ffreestanding -nostdlib -nostartfiles -static
-T runtime/link.ld   ... -lgcc
```

`-march=rv32i` 不含 Zicsr、Zifencei、M、C 擴充，GCC 不會產生 CSR、FENCE.I、乘除法或壓縮指令。

## 7. GitHub Repository 與協作規範

### 7.1 Repository

名稱：`RV32Wolf-From-RTL-to-3D-Gaming`（雙方共用同一個 repo，https://github.com/jimmyqazw/RV32Wolf-From-RTL-to-3D-Gaming）

| 資料夾 | 內容 | 負責人 |
|---|---|---|
| `rtl/` | SystemVerilog CPU | 硬體 |
| `rtl/tb/` | 模組 unit testbench | 硬體 |
| `emulator/` | Rust Emulator | 軟體 |
| `runtime/` | Bare-metal Runtime、linker script、startup code | 軟體 |
| `simulator/` | Verilator Host（C++） | 軟體 |
| `applications/` | 測試程式與遊戲 | 軟體 |
| `verification/` | 測試、差分測試工具、riscv-tests 環境 | 共用 |
| `docs/` | 規格與架構文件（規格只有 `docs/spec.md`） | 共用 |
| `third_party/` | 第三方開源程式碼 | 共用 |

### 7.2 分支規則

- `main` 為受保護分支，只能透過 PR 合併。
- 分支命名：硬體 `hw/<功能>`，軟體 `sw/<功能>`，規格修改 `spec/<主題>`。

### 7.3 開發規則

1. 每個功能使用獨立的 Git branch。
2. 不直接修改對方負責的模組，除非雙方同意。
3. 不擅自修改共用介面（本檔第二部分）。
4. 新增功能時必須附帶測試。
5. 合併前必須執行相關測試。
6. 架構變更必須更新文件。
7. 使用 Pull Request 進行程式碼審查。
8. 使用 GitHub Issues 記錄 Bug 與任務。
9. 使用 `CLAUDE.md` 定義 AI 開發助手的共同規範。
10. 不提交密碼、API Key 或其他敏感資訊。

### 7.4 共用測試：riscv-tests rv32ui

兩邊都必須通過官方 `riscv-tests` 的 `rv32ui`（`-p` 版本的測試本體），但官方環境不能直接用：它的開頭會執行 CSR 指令（本規格視為非法），並用 ECALL 回報結果。因此我們自備測試環境，放在 `verification/riscv-tests-env/`：

`riscv_test.h` 的行為：

| 巨集 | 我們的定義 |
|---|---|
| `RVTEST_RV32U` | 空 |
| `TESTNUM` | `gp`（x3），與官方相同 |
| `RVTEST_CODE_BEGIN` | `.section .text.init` / `.globl _start` / `_start:`，不做任何 CSR 初始化 |
| `RVTEST_CODE_END` | 空 |
| `RVTEST_PASS` | 對 `0x10040004` 執行 `SW x0`（exit code 0） |
| `RVTEST_FAIL` | 計算 `(gp << 1) \| 1`，以 SW 寫到 `0x10040004` |
| `RVTEST_DATA_BEGIN` / `RVTEST_DATA_END` | 只放 `.align 4` 與 `begin_signature` / `end_signature` 標籤，不定義 `tohost` |

- 連結時使用本專案的 linker script，從位址 `0x00000000` 開始（官方是 `0x80000000`）。
- 測試結果：exit code 0 為通過；非 0 時，`exit_code >> 1` 為失敗的測試編號。
- 排除的測試：
  - `fence_i`：需要 Zifencei，本 CPU 將 FENCE.I 視為非法指令。
  - `ma_data`：測試未對齊存取的硬體支援，本 CPU 規定未對齊存取一律 fault。
- 其餘 rv32ui 測試（`simple`、`add` … `xori`、`ld_st`、`st_ld` 等）兩邊都必須通過，而且兩邊的 trace 必須完全相同。

## 8. CPU 規格與指令範圍

### 8.1 基本參數

| 項目 | 規格 |
|---|---|
| ISA | RV32I |
| Register | 32 個，32-bit，x0 恆為 0 |
| 指令寬度 | 32-bit（不支援 C 擴充，IALIGN = 32） |
| 位址寬度 | 32-bit |
| Endianness | Little-endian（指令與資料皆是） |
| Reset PC | `0x00000000` |
| Cache / MMU | 不支援 |
| Interrupt / Trap | 不支援 |
| Floating Point | 不支援 |
| M 擴充 | 第一版不支援，乘除法由 libgcc 以軟體處理 |
| CSR | 不支援，所有 CSR 指令皆為非法指令 |
| 時序 | 單週期：每個時脈週期執行並 commit 恰好一條指令 |

### 8.2 支援的指令

RV32I 的 37 條基本指令，加上 FENCE、ECALL、EBREAK：

- `LUI, AUIPC, JAL, JALR`
- `BEQ, BNE, BLT, BGE, BLTU, BGEU`
- `LB, LH, LW, LBU, LHU, SB, SH, SW`
- `ADDI, SLTI, SLTIU, XORI, ORI, ANDI, SLLI, SRLI, SRAI`
- `ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND`
- `FENCE`：當成 NOP（next_pc = pc + 4，不寫回）。
- `ECALL`、`EBREAK`：停機（HALT）。

### 8.3 合法編碼表（不在表中的編碼一律為非法指令，cause 0）

以 `inst[6:0]` = opcode、`inst[14:12]` = funct3、`inst[31:25]` = funct7 表示。

| opcode | 指令 | 合法條件 |
|---|---|---|
| `0110111` | LUI | 無其他條件 |
| `0010111` | AUIPC | 無其他條件 |
| `1101111` | JAL | 無其他條件 |
| `1100111` | JALR | funct3 = `000` |
| `1100011` | BRANCH | funct3 ∈ {000 BEQ, 001 BNE, 100 BLT, 101 BGE, 110 BLTU, 111 BGEU} |
| `0000011` | LOAD | funct3 ∈ {000 LB, 001 LH, 010 LW, 100 LBU, 101 LHU} |
| `0100011` | STORE | funct3 ∈ {000 SB, 001 SH, 010 SW} |
| `0010011` | OP-IMM | funct3 = 001 (SLLI) 時 funct7 必須為 `0000000`；funct3 = 101 時 funct7 必須為 `0000000` (SRLI) 或 `0100000` (SRAI)；其他 funct3（ADDI/SLTI/SLTIU/XORI/ORI/ANDI）無條件 |
| `0110011` | OP | funct7 = `0000000`：任意 funct3；funct7 = `0100000`：funct3 只能是 000 (SUB) 或 101 (SRA)；其他 funct7 一律非法（包含 M 擴充的 `0000001`） |
| `0001111` | FENCE | funct3 = `000`，其餘欄位不檢查。funct3 = `001`（FENCE.I）與其他值皆為非法 |
| `1110011` | SYSTEM | 只有 `inst == 0x00000073`（ECALL）與 `inst == 0x00100073`（EBREAK）合法；其他（CSRRW/CSRRS/CSRRC/CSRRWI/CSRRSI/CSRRCI、MRET、SRET、WFI…）皆非法 |

補充：
- 其他 opcode 皆為非法，包含 `inst[1:0] != 2'b11` 的編碼（例如 `0x00000000`），以及 `0xFFFFFFFF`。
- `ADDI x0, x0, 0`（NOP）等寫入 x0 的指令合法，只是不寫回。
- 合法指令中除上表條件外的欄位一律不檢查。

## 9. 邊界行為與錯誤處理

### 9.1 邊界行為

- 寫入 x0 一律忽略；trace 的 `rd` 與 `rd_wdata` 填 0。
- 位移量只取低 5 bit（register 版本取 `rs2[4:0]`，immediate 版本取 `inst[24:20]`）。
- SLT/SLTI 為有號比較；SLTU/SLTIU 為無號比較（SLTIU 的 immediate 先符號擴展再做無號比較）。
- JALR 的目標位址 = `(rs1 + imm) & ~1`。
- JAL/JALR 寫回 `rd = pc + 4`。若 `rd == rs1`（JALR），目標位址使用「寫回前」的 rs1。
- Load 到 x0：仍然執行記憶體存取與所有 fault 判斷，只是不寫回。
- 所有加法與位址計算皆為 32-bit 取模（wrap-around），不會產生 overflow fault。

### 9.2 Fault 定義

fault 發生時，CPU 停在出錯的那條指令上：不寫回暫存器、不 commit store、PC 不更新，拉起 `fault` 並回報 `fault_cause`。沒有 trap，不跳到例外處理程式。

| cause | 名稱 | 觸發條件 |
|---|---|---|
| 0 | 非法指令 | 編碼不在 8.3 的合法表中 |
| 1 | 未對齊跳轉目標 | 本指令為「實際發生跳轉」的 branch、JAL 或 JALR，且目標位址 `bit[1] == 1`（bit[0] 對 JAL/branch 恆為 0，JALR 已清 0）。未跳轉的 branch 不檢查。fault 記在這條跳轉指令上，pc 為跳轉指令的位址。 |
| 2 | 未對齊 load | LH/LHU 位址 `bit[0] != 0`，或 LW 位址 `bit[1:0] != 0` |
| 3 | 未對齊 store | SH 位址 `bit[0] != 0`，或 SW 位址 `bit[1:0] != 0` |
| 4 | 存取錯誤 | 取指：`imem_fault == 1`（PC 超出 RAM 範圍 `0x00000000–0x00FFFFFF`）；資料：`dmem_fault == 1`（未對應位址，或對 MMIO 暫存器使用 LW/SW 以外的寬度） |
| 5–7 | 保留 | 不使用 |

說明：
- 跳到 RAM 以外但對齊的位址（例如 `0x01000000`）時，跳轉指令本身正常 commit（status OK）；下一條指令在取指時發生 cause 4，該行的 pc 為 `0x01000000`、inst 為 `00000000`。
- 循序執行超出 RAM 末端時同理。
- 只有 RAM 可以取指；從 Framebuffer 或 MMIO 位址取指皆為 cause 4。

### 9.3 判斷優先順序（同一條指令符合多種錯誤時，取最高者）

1. 取指存取錯誤（4）：`imem_fault == 1`，此時不解碼指令。
2. 非法指令（0）。
3. 未對齊跳轉目標（1）。
4. 未對齊 load / store（2 / 3）：此時 CPU 不得拉起 `dmem_valid`。
5. 資料存取錯誤（4）：`dmem_fault == 1`。

### 9.4 Reset 狀態

- `rst_n` 為非同步、低電位有效。
- reset 後：PC = `0x00000000`，x1–x31 全為 0，`halt = fault = 0`，已執行指令數 = 0。
- sp 由軟體 startup code 設定（見 15）。
- reset 期間：`tr_valid = 0`、`dmem_valid = 0`。

## 10. Memory Map

| 位址範圍 | 裝置 | 大小 | 存取 |
|---|---|---|---|
| `0x00000000–0x00FFFFFF` | Main RAM | 16 MiB | 讀寫、可取指 |
| `0x10000000–0x1000FFFF` | Framebuffer | 64 KiB | 讀寫（顯示前 38,400 Bytes） |
| `0x10010000` | Display Control | 4 Bytes | 只寫 |
| `0x10020000` | Keyboard | 4 Bytes | 唯讀 |
| `0x10030000` | Timer | 4 Bytes | 唯讀 |
| `0x10040000` | Debug Output | 4 Bytes | 只寫 |
| `0x10040004` | Program Exit | 4 Bytes | 只寫 |

- Little-endian。
- RAM 從 0 開始，大小 16 MiB；程式從位址 0 開始擺放，不分 ROM 與 RAM。
- 表中未列出的位址皆為「未對應」，load/store 一律 cause 4。例如：`0x01000000–0x0FFFFFFF`、`0x10010004–0x1001FFFF`、`0x10040008` 以上。
- Framebuffer 的 64 KiB 全部可存取；超過 38,400 Bytes 的部分當一般記憶體，不顯示。
- 硬體 CPU、Rust Emulator、Runtime 與遊戲必須使用相同的 Memory Map。

## 11. MMIO 周邊定義

### 11.0 共通存取規則

- RAM 與 Framebuffer 是一般記憶體，允許 byte、half、word 讀寫（仍須自然對齊，否則 cause 2/3）。
- MMIO 暫存器（Display Control、Keyboard、Timer、Debug Output、Program Exit）只允許 LW/SW。使用 LB/LBU/LH/LHU/SB/SH 一律 cause 4。此規則優先於「寫入唯讀暫存器時忽略」，例如對 Timer 執行 SB 是 cause 4，不是忽略。
- 讀取只寫暫存器（Display Control、Debug Output、Program Exit）一律回傳 0。
- 寫入唯讀暫存器（Keyboard、Timer）直接忽略、不 fault；trace 仍照常記錄這筆 store（status OK）。
- 開機時 RAM（程式映像以外的部分）與 Framebuffer 內容全為 0。

### 11.1 Framebuffer（`0x10000000`）

| 項目 | 規格 |
|---|---|
| 解析度 | 160 x 120 |
| 像素格式 | RGB565：bit[15:11] = R、bit[10:5] = G、bit[4:0] = B |
| 每像素 | 16-bit，little-endian（低位元組在低位址） |
| 一幀大小 | 38,400 Bytes |
| 排列 | Row-major，左上角為 (0,0) |
| 像素位址 | `0x10000000 + (y * 160 + x) * 2` |

CPU 計算像素並寫入 Framebuffer；Host 把 Framebuffer 轉成視窗畫面。

### 11.2 Display Control（`0x10010000`，只寫）

- 寫入值為 1 時，Host 更新顯示畫面（並依 14.3 輸出 frame dump）；寫入其他值則忽略。
- 讀取回傳 0。

### 11.3 Keyboard（`0x10020000`，唯讀）

讀取時回傳按鍵狀態 bitmask（1 = 按下）：

| Bit | 按鍵 | 功能 |
|---|---|---|
| 0 | W | 前進 |
| 1 | S | 後退 |
| 2 | A | 向左轉 |
| 3 | D | 向右轉 |
| 4 | Space | 預留 |
| 5 | ESC | 離開 |

- bit[31:6] 讀取時固定為 0；寫入忽略。
- 互動模式下由 Host 讀取實際鍵盤；差分測試時使用預錄輸入檔（14.2）。

### 11.4 Timer（`0x10030000`，唯讀）

- 單位為虛擬毫秒，不使用真實時間。
- `timer = floor(instret / 10000)`，32-bit，超過時 wrap-around。
- `instret` = 這條 LW 之前已 commit 的指令數（reset 後為 0，不含本條，不含發生 fault 的指令）。由於是單週期 CPU，`instret` 等於 reset 解除後到這條指令之前的週期數。
- RTL Host 與 Emulator 使用同一個公式。寫入忽略。

### 11.5 Debug Output（`0x10040000`，只寫）

- 寫入值的低 8 bit 當作一個字元，輸出到 Host 的 stdout（必須用 SW）。
- 讀取回傳 0。

### 11.6 Program Exit（`0x10040004`，只寫）

- 寫入的 32-bit 值就是 exit code，0 代表通過（必須用 SW）。
- 成功寫入（無 dmem_fault）的那條 SW 正常 commit，同時 CPU 拉起 `halt` 並停住（D1）。
- CPU 內部判斷條件：`store && funct3 == SW && 有效位址 == 0x10040004 && dmem_fault == 0`。這是 CPU 唯一自行解碼的 MMIO 位址。
- 對此位址使用 SB/SH 為 cause 4；LW 讀取回傳 0，且不會 halt。

### 11.7 移植遊戲：Lode's Raycasting Tutorial（無貼圖版）

- 來源：Lode Vandevenne 的 `raycaster_flat.cpp`
  - https://lodev.org/cgtutor/raycasting.html
  - https://lodev.org/cgtutor/files/raycaster_flat.cpp
- 授權：BSD 風格 2-clause（Copyright (c) 2004-2021 Lode Vandevenne）。可修改並以原始碼或二進位重新散佈，但必須保留版權聲明、授權條件與免責聲明；散佈二進位時，文件中要附上同一段聲明。
- 選擇理由：程式小、邏輯集中在一個主迴圈，容易改成定點數。
- 移植要點：
  - 原檔為 C++，用到 `std::string`、`std::vector`、`iostream`；核心演算法改寫成純 C。
  - 移除 QuickCG 與 SDL，改成直接寫 Framebuffer、讀 Keyboard/Timer MMIO。
  - RV32I 沒有 FPU：`double` 與 `sin`/`cos` 改成定點數與查表。
- 授權處理：原始檔放在 `third_party/lodev_raycaster/`，保留原授權標頭並附上 LICENSE；README 標示第三方程式碼與授權。

## 12. CPU Top Module 介面（`rtl/cpu_top.sv`）

### 12.1 Port 定義

```systemverilog
module cpu_top (
  input  logic        clk,
  input  logic        rst_n,             // 非同步 reset，低電位有效，reset 後 PC=0

  // 指令埠（組合讀取）
  output logic [31:0] imem_addr,         // = 目前 PC
  input  logic [31:0] imem_rdata,
  input  logic        imem_fault,        // Host 組合判斷：imem_addr >= 0x01000000 -> cause 4

  // 資料埠（組合讀取，於 posedge 寫入）
  output logic        dmem_valid,        // 本週期有 load 或 store
  output logic        dmem_we,           // 1 = store，0 = load
  output logic [31:0] dmem_addr,         // 已對齊到 word 邊界（低 2 bit 為 0）
  output logic [3:0]  dmem_be,           // byte enable，load 與 store 都要正確輸出
  output logic [31:0] dmem_wdata,        // 已依 byte lane 擺好位置
  input  logic [31:0] dmem_rdata,        // 整個對齊 word 的內容
  input  logic        dmem_fault,        // Host 組合判斷：未對應位址或 MMIO 寬度不合法 -> cause 4

  // 狀態
  output logic        halt,
  output logic        fault,
  output logic [2:0]  fault_cause,       // 0 非法指令, 1 未對齊跳轉目標, 2 未對齊 load,
                                         // 3 未對齊 store, 4 存取錯誤, 5-7 保留

  // commit trace
  output logic        tr_valid,
  output logic [31:0] tr_pc, tr_inst, tr_next_pc,
  output logic [4:0]  tr_rd,             // 0 = 沒有寫回
  output logic [31:0] tr_rd_wdata,
  output logic [31:0] tr_mem_addr, tr_mem_wdata,
  output logic [3:0]  tr_mem_be          // 0 = 沒有 store
);
```

### 12.2 資料埠規則

- 記憶體為 Harvard 雙埠，由 Host（Verilator C++）提供；CPU 內部不放 RAM。
- 除 Program Exit（D1）外，MMIO 位址解碼都在 Host 端。
- `dmem_be` 對應表（`off = 有效位址[1:0]`）：

| 指令 | off=0 | off=1 | off=2 | off=3 |
|---|---|---|---|---|
| LB/LBU/SB | `0001` | `0010` | `0100` | `1000` |
| LH/LHU/SH | `0011` | 未對齊 | `1100` | 未對齊 |
| LW/SW | `1111` | 未對齊 | 未對齊 | 未對齊 |

- `dmem_wdata`：store 資料左移 `8*off` bit；未致能 lane 的內容不限（Host 必須只寫入 `dmem_be` 致能的 byte）。
- `dmem_rdata`：Host 回傳整個對齊 word；CPU 依 off 取出對應 byte/half，並做符號或零擴展。
- 以下情況 `dmem_valid` 必須為 0：非 load/store 指令、`imem_fault == 1`、非法指令、未對齊 load/store、CPU 已停住。
- Host 的 `dmem_fault` 組合邏輯（只在 `dmem_valid == 1` 時有意義）：

```
if      (addr <  0x01000000)                       fault = 0   // RAM
else if (addr >= 0x10000000 && addr < 0x10010000)  fault = 0   // Framebuffer
else if (addr in {0x10010000, 0x10020000, 0x10030000,
                  0x10040000, 0x10040004})          fault = (be != 4'b1111)
else                                               fault = 1   // 未對應
```

- Host 只在 `dmem_valid && dmem_we && !dmem_fault` 時，於 posedge 執行寫入及其副作用（Debug 輸出字元、Display 更新、記錄 exit code）。

### 12.3 時序與狀態訊號（D8）

- 單週期：CPU 未停住時，每個週期執行恰好一條指令，所有 trace 輸出在該週期為組合輸出，`tr_valid = 1`。
- 暫存器寫回、PC 更新、Host 的 store 都在該週期結束的 posedge 生效。
- 發生 fault 或 halt 的那個週期：
  - `tr_valid = 1`，trace 輸出這條指令（格式見 13.4）。
  - `fault`（及 `fault_cause`）或 `halt` 在同一週期以組合邏輯拉起，並於 posedge 鎖存，此後一直維持到 reset。
  - fault：不寫回、不 commit store、PC 不更新。
  - halt（ECALL/EBREAK）：不寫回、PC 不更新。
  - halt（Program Exit 的 SW）：store 照常 commit，PC 不更新。
- 停住之後：`tr_valid = 0`、`dmem_valid = 0`，PC 維持不變；`fault_cause` 保持穩定。
- `halt` 與 `fault` 不會同時為 1。

### 12.4 Host 行為（RTL Host 與 Emulator 必須一致，D13）

- 每個週期在 posedge 之前取樣：`tr_valid == 1` 時輸出一行 trace；之後若 `halt` 或 `fault` 為 1，便結束模擬。
- 指令數上限：可設定 `--max-insts N`，預設 100,000,000。達到上限時結束模擬，但不輸出額外的 trace 行。
- 結束時在 stderr 印出一行摘要（不屬於 trace）：
  - `EXIT <code十進位>`（Program Exit）
  - `HALT ECALL` 或 `HALT EBREAK`
  - `FAULT <cause> at <pc hex>`
  - `TIMEOUT`
- Host 行程的 exit code：Program Exit 寫入 0 → 0；寫入非 0 → 1；ECALL/EBREAK → 0；FAULT → 2；TIMEOUT → 3。

### 12.5 與原計畫 5.5 節訊號對照

| 計畫名稱 | 訊號 |
|---|---|
| Instruction Address | `imem_addr` |
| Instruction Read Data | `imem_rdata` |
| Data Memory Address | `dmem_addr` |
| Data Memory Read Data | `dmem_rdata` |
| Data Memory Write Data | `dmem_wdata` |
| Memory Valid | `dmem_valid` |
| Write Enable | `dmem_we` |
| Byte Enable | `dmem_be` |
| Halt | `halt` |
| Fault | `fault`、`fault_cause`（CPU 輸出）；`imem_fault`、`dmem_fault`（Host 輸入） |

## 13. Differential Testing 與 Commit Trace 格式

### 13.1 原則

每 commit 一條指令（包含最後發生 HALT 或 FAULT 的那條），RTL Host 與 Rust Emulator 都輸出一行 trace，格式完全相同，比對時直接用 `diff`。

### 13.2 格式

```
<pc> <inst> <next_pc> <rd> <rd_wdata> <mem_addr> <mem_wdata> <mem_be> <status>
```

範例：

```
00000010 00a50533 00000014 10 0000002a 00000000 00000000 0 OK
```

- `pc`、`inst`、`next_pc`、`rd_wdata`、`mem_addr`、`mem_wdata`：小寫 8 位 hex，不加 `0x`。
- `rd`：十進位 0–31，不補 0。
- `mem_be`：十進位 0–15。
- 欄位之間用一個空白分隔，行尾為 LF（`\n`），沒有表頭、沒有空行。
- `status` 只有三種：`OK`、`HALT`、`FAULT:<cause>`（cause 為十進位 0–4）。
- 只記 store、不記 load；load 的結果反映在 `rd_wdata`。

### 13.3 Store 欄位（D2）

- `mem_addr` = 對齊到 word 的位址（`有效位址 & ~3`），與 `dmem_addr` 相同。
- `mem_wdata` = 已移到 byte lane 的資料，未致能的 lane 一律補 0。
- `mem_be` = byte enable 的十進位值（SB：1/2/4/8；SH：3/12；SW：15）。
- 例：`x5 = 0x123456ab`
  - `SB x5, 3(x0)` → `00000000 ab000000 8`
  - `SH x5, 2(x0)` → `00000000 56ab0000 12`
  - `SW x5, 0(x0)` → `00000000 123456ab 15`
- RTL 的 `tr_mem_wdata` 也必須遮罩成這個格式（與 `dmem_wdata` 的 don't-care lane 不同）。

### 13.4 各類指令的欄位

| 類別 | rd | rd_wdata | mem 三欄 | next_pc | status |
|---|---|---|---|---|---|
| ALU、LUI、AUIPC | rd（x0 填 0） | 結果（x0 填 0） | 0 | pc+4 | OK |
| JAL、JALR | rd（x0 填 0） | pc+4（x0 填 0） | 0 | 跳轉目標 | OK |
| Branch | 0 | 0 | 0 | 目標或 pc+4 | OK |
| Load | rd（x0 填 0） | 擴展後的值（x0 填 0） | 0 | pc+4 | OK |
| Store（含寫唯讀暫存器被忽略） | 0 | 0 | 照實填寫 | pc+4 | OK |
| FENCE | 0 | 0 | 0 | pc+4 | OK |
| ECALL、EBREAK | 0 | 0 | 0 | **pc**（停在原地） | HALT |
| SW 到 Program Exit | 0 | 0 | `10040004 <exit code> 15` | **pc** | HALT |
| 任何 fault | 0 | 0 | 0 | **pc** | FAULT:n |

- FAULT 行：`pc`、`inst` 照實填寫；取指失敗（cause 4 來自 `imem_fault`）時 `inst` 填 `00000000`。
- 範例：
  - `00000100 00000073 00000100 0 00000000 00000000 00000000 0 HALT`
  - `00000020 00a5a023 00000020 0 00000000 00000000 00000000 0 FAULT:3`
  - `01000000 00000000 01000000 0 00000000 00000000 00000000 0 FAULT:4`

### 13.5 與原計畫 5.6 節欄位對照

| 計畫名稱 | 欄位 |
|---|---|
| Instruction | `inst` |
| Current PC | `pc` |
| Next PC | `next_pc` |
| Destination Register | `rd` |
| Register Write Data | `rd_wdata` |
| Memory Address | `mem_addr` |
| Memory Write Data | `mem_wdata` |
| Memory Byte Enable | `mem_be` |
| Halt / Fault Status | `status` |

## 14. 決定性要求

兩邊的 trace 要能逐行比對，因此測試時必須使用相同的初始記憶體與程式、鍵盤輸入、虛擬時間。

### 14.1 程式映像

- 差分測試統一使用 raw binary（`.bin`）：由 ELF 經 `riscv64-unknown-elf-objcopy -O binary` 產生，載入到位址 `0x00000000`。
- 映像大小不得超過 16 MiB；RAM 其餘部分與 Framebuffer 初始為 0；x1–x31 初始為 0。
- Emulator 可以額外支援直接載入 ELF，但差分測試以 `.bin` 為準。

### 14.2 預錄鍵盤輸入檔（D9）

文字檔，副檔名 `.keys`：

```
# <instret 十進位> <bitmask hex>
0        00
2500000  01
4000000  05
6000000  00
```

- 每行兩個欄位：`instret`（十進位）與 bitmask（hex，不加 `0x`）。`#` 開頭為註解，空行忽略。
- `instret` 必須遞增。
- 讀取 Keyboard 時的值 = 「`instret ≤ 該 LW 之前已 commit 指令數`」的最後一行的 bitmask；在第一行之前，或沒有提供檔案時，值為 0。
- Emulator 的互動模式可錄製此格式，供 RTL 重播。

### 14.3 畫面比對（D10）

- 啟用 `--frames <dir>` 時，每次 Display Control 寫入 1，就把 Framebuffer 前 38,400 Bytes 原樣存成 `<dir>/frame_NNNNN.bin`（NNNNN 從 00000 開始，十進位補 0）。
- Level 4「畫面一致」的判定：兩邊所有 frame 檔逐一以 `cmp` 比對相同。
- 遊戲很長時可以關閉 trace（`--no-trace`），只比對 frame dump 與 exit code。

### 14.4 統一的 Host 命令列參數（RTL Host 與 Emulator 相同）

| 參數 | 說明 |
|---|---|
| `<program.bin>` | 程式映像（必要） |
| `--trace <file>` | 輸出 commit trace；未指定時不輸出 |
| `--keys <file>` | 預錄鍵盤輸入檔 |
| `--frames <dir>` | 輸出 frame dump |
| `--max-insts <N>` | 指令數上限，預設 100000000 |
| `--headless` | 不開視窗（測試用） |

## 15. 軟體執行環境約定

- Linker script：`.text` 從 `0x00000000` 開始，`_start` 必須是位址 0 的第一條指令。
- Startup code：設定 `sp = 0x01000000`（RAM 頂端，stack 往下長），清除 `.bss`，呼叫 `main`；`main` 回傳後把回傳值寫到 Program Exit。
- 不使用任何 CSR、FENCE.I、ECALL（結束程式一律寫 Program Exit）。
- MMIO 存取必須用 `volatile uint32_t*`，並以 32-bit 讀寫（Framebuffer 除外）。

---

# 第三部分　時程與驗收

## 16. 開發流程

| 階段 | 日期 | 內容 | 階段目標 |
|---|---|---|---|
| Phase 1 | Day 1（共同） | 建 repo、簽核本規格、安裝工具、確認遊戲 | 雙方開始獨立開發 |
| Phase 2 | Day 2–5 | 硬體：ALU、Register File、Decoder、Control、基本 Testbench。軟體：Emulator、Register/Memory Model、RV32I、編譯環境 | 兩邊都能跑基本組合語言測試 |
| Phase 3 | Day 6–8 | 硬體：Branch/Jump、Load/Store、整合、驗證所有指令。軟體：Runtime、Startup、Linker Script、Loader、Verilator Host | 兩邊都能跑同一份 C 程式（排序、矩陣、Fibonacci） |
| Phase 4 | Day 9–10（共同） | 同一執行檔載入兩套系統逐條比對；修 bug；驗證記憶體與 MMIO | rv32ui 全部通過、測試範圍內無不一致 |
| Phase 5 | Day 11–12 | 硬體：驗證 Framebuffer/Keyboard MMIO、遊戲除錯。軟體：顯示、鍵盤、移植遊戲 | 簡單圖形 → 3D 迷宮 → 玩家移動 |
| Phase 6 | Day 13–14（共同） | README、架構文件、測試結果、波形、Build Scripts、Demo Video、第三方授權 | 他人可依 README 重現 |

## 17. 硬體負責人逐日時程

| 日期 | 工作 |
|---|---|
| Day 1 | 與夥伴簽核本規格；裝好 WSL2 環境；建 repo |
| Day 2–5 | H1、H2：PC、ALU、Register File、Immediate Generator、Decoder、Control、Branch、JAL/JALR、Write-back；每個模組都要有 unit testbench |
| Day 6–8 | H3、H5 前半：Load/Store、sign extension、byte enable、所有 fault；cpu_top 整合；通過 rv32ui |
| Day 9–10 | 提供 commit trace，與 Emulator 逐條比對並修掉 RTL bug |
| Day 11–12 | H4：MMIO 存取驗證；遊戲在 RTL 上出問題時負責除錯 |
| Day 13–14 | 架構圖、介面文件、波形、Verilator lint 與 Yosys 綜合報告、README 硬體部分 |

## 18. 驗收標準

**Level 1：基本 CPU**
- RTL CPU 與 Rust Emulator 都能執行 RV32I 指令。
- rv32ui（排除 `fence_i`、`ma_data`）兩邊全部通過。

**Level 2：程式執行**
- 成功編譯 C 程式；兩邊都能執行同一份 `.bin`。
- 差分測試 trace 完全一致。

**Level 3：圖形輸出（最低完整交付目標）**
- CPU 能寫入 Framebuffer，Host 正確顯示。
- CPU 能讀取鍵盤輸入。

**Level 4：3D 遊戲畫面（主要挑戰目標）**
- 成功移植 Raycasting Engine；Emulator 能輸出 3D 迷宮。
- RTL CPU 能執行相同的遊戲機器碼。
- 相同 `.keys` 輸入下，兩邊的 frame dump 完全相同（14.3）。

**Level 5：可操作遊戲（進階目標）**
- 前進、後退、左右轉向；牆壁碰撞偵測；持續更新畫面。
- 不保證 RTL 模擬能達到即時幀率。

## 19. 第一階段不包含

Pipelined CPU、Branch Predictor、Cache、MMU、Interrupt/Trap、CSR、M/C/F 擴充、Linux、Multi-core、FPU、GPU、完整遊戲引擎開發、音效、檔案系統、實體 FPGA 部署、Wolfenstein 3D 或 DOOM 完整移植。以上可作為未來擴充方向。

最終 Repository 應包含：RTL CPU、Rust Emulator、Bare-metal Runtime、虛擬螢幕與鍵盤、遊戲移植成果、差分測試框架、自動化測試與建置腳本、CPU 架構與介面文件、測試與驗證報告、Demo Video。

## 20. 變更紀錄

| 版本 | 日期 | 內容 | 同意 |
|---|---|---|---|
| v1.0 | 2026-12-11 | 由草案整理；新增 D1–D14 決議 | 硬體：☐　軟體：☐ |
