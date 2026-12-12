# CPU 架構（RV32I 單週期）

本文件說明 `rtl/` 中 CPU 的內部結構。對外介面（port、時序、Host 的責任）見 [cpu_interface.md](cpu_interface.md)，共同規格見 [spec.md](spec.md)。

![CPU datapath](img/cpu_datapath.svg)

## 1. 概要

| 項目 | 內容 |
|---|---|
| ISA | RV32I（37 條基本指令），FENCE = NOP，ECALL / EBREAK = 停機 |
| 架構 | 單週期：每個時脈週期取指、執行並 commit 一條指令 |
| 記憶體 | Harvard 雙埠，由 Host 提供，組合讀取，store 在 posedge 生效 |
| 例外 | 沒有 trap：fault 時 CPU 停在出錯的指令上，回報 `fault_cause` |
| Reset | 非同步、低電位有效；PC = 0、x1–x31 = 0 |
| 規模 | 1,029 個正反器，約 2,100 個 LUT（見 [synthesis_report.md](synthesis_report.md)） |

一個週期內的資料流向：

```
PC ─► 取指 ─► 解碼 ─► 讀 register file ─► ALU ─┬─► LSU ─► Host 資料埠 ─► load 資料 ─┐
                                              ├─► Next PC                          │
                                              └──────────────► write-back mux ◄────┘
                    fault / halt 判斷 ─► 決定這條指令能否 commit
posedge：register file 寫回、PC 更新、Host 執行 store、halt / fault 鎖存
```

## 2. 模組

| 檔案 | 模組 | 類型 | 功能 |
|---|---|---|---|
| `rv32_pkg.sv` | `rv32_pkg` | package | ALU 運算碼、immediate 格式、opcode 常數、控制訊號結構 `ctrl_t` |
| `cpu_top.sv` | `cpu_top` | 時序 + 組合 | 頂層：PC、各模組連線、next-PC、fault 優先順序、halt、commit、trace |
| `decoder.sv` | `decoder` | 組合 | 依規格 8.3 的合法編碼表解碼，輸出 `ctrl_t` |
| `regfile.sv` | `regfile` | 時序 | 32 × 32-bit，兩個組合讀取埠、一個 posedge 寫入埠，x0 恆為 0 |
| `imm_gen.sv` | `imm_gen` | 組合 | I / S / B / U / J 五種 immediate，符號擴展 |
| `alu.sv` | `alu` | 組合 | ADD、SUB、SLL、SLT、SLTU、XOR、SRL、SRA、OR、AND |
| `branch_unit.sv` | `branch_unit` | 組合 | BEQ、BNE、BLT、BGE、BLTU、BGEU 的條件判斷 |
| `lsu.sv` | `lsu` | 組合 | byte enable、store 資料擺到 byte lane、對齊檢查、load 擷取與擴展 |

CPU 內部沒有任何記憶體陣列，RAM、Framebuffer 和 MMIO 都在 Host 端（規格 12）。

## 3. 各類指令如何使用 datapath

ALU 除了做運算，也負責算記憶體位址和跳轉目標，所以每條指令都會用到它。

| 指令類別 | ALU 輸入 A | ALU 輸入 B | immediate | ALU 運算 | 寫回 rd | Next PC |
|---|---|---|---|---|---|---|
| R 型（ADD…AND） | rs1 | rs2 | — | 依 funct3 / funct7 | ALU 結果 | pc + 4 |
| I 型運算（ADDI…SRAI） | rs1 | imm | I | 依 funct3 / funct7 | ALU 結果 | pc + 4 |
| LUI | 0 | imm | U | ADD | ALU 結果 | pc + 4 |
| AUIPC | pc | imm | U | ADD | ALU 結果 | pc + 4 |
| LOAD | rs1 | imm | I | ADD（位址） | load 資料 | pc + 4 |
| STORE | rs1 | imm | S | ADD（位址） | 不寫回 | pc + 4 |
| BRANCH | pc | imm | B | ADD（目標） | 不寫回 | 成立 ? 目標 : pc + 4 |
| JAL | pc | imm | J | ADD（目標） | pc + 4 | 目標 |
| JALR | rs1 | imm | I | ADD（目標） | pc + 4 | 目標（bit 0 清 0） |
| FENCE | — | — | — | — | 不寫回 | pc + 4 |
| ECALL / EBREAK | — | — | — | — | 不寫回 | 停在原地（halt） |

這些選擇由 decoder 輸出的 `ctrl_t` 決定：

| 欄位 | 意義 |
|---|---|
| `illegal` | 非法指令。此時其他欄位全部為 0，即使頂層漏擋也不會有副作用 |
| `reg_we` | 這條指令要寫 rd（頂層還會再擋 rd = x0 與 fault） |
| `alu_op` | ALU 運算 |
| `a_sel` | ALU 輸入 A：`A_RS1`、`A_PC`、`A_ZERO` |
| `b_sel` | ALU 輸入 B：`B_RS2`、`B_IMM` |
| `imm_type` | immediate 格式：`IMM_I/S/B/U/J` |
| `wb_sel` | 寫回來源：`WB_ALU`、`WB_MEM`、`WB_PC4` |
| `mem_read` / `mem_write` | load / store；寬度與有無號由 funct3 決定 |
| `branch` / `jal` / `jalr` | 跳轉種類 |
| `sys_halt` | ECALL / EBREAK |

## 4. Fault、halt 與 commit

`cpu_top` 用一個 `running` 訊號表示 CPU 正在執行（reset 已解除、還沒 halt、還沒 fault）。每個 running 的週期，依規格 9.3 的優先順序判斷這條指令有沒有 fault：

| 優先順序 | cause | 條件 |
|---|---|---|
| 1 | 4 | `imem_fault`：取指位址超出 RAM。此時不使用解碼結果 |
| 2 | 0 | decoder 判定非法 |
| 3 | 1 | 實際跳轉，且目標位址 bit 1 = 1 |
| 4 | 2 / 3 | load / store 未對齊。此時 `dmem_valid` 保持 0，不會送到匯流排 |
| 5 | 4 | `dmem_fault`：Host 回報未對應位址或 MMIO 寬度不合法 |

```
commit   = running && !fault_now
halt_now = commit && (ECALL || EBREAK || SW 到 0x10040004)
```

| 情況 | 寫回 rd | Host 執行 store | PC 更新 | 之後 |
|---|---|---|---|---|
| 一般指令 | 是 | 是 | next_pc | 繼續執行 |
| fault | 否 | 否（Host 看到 `dmem_fault` 也不寫） | 不變 | `faulted_q` 鎖存，停住 |
| ECALL / EBREAK | 否 | 否 | 不變 | `halted_q` 鎖存，停住 |
| SW 到 Program Exit | 否 | 是（Host 記錄 exit code） | 不變 | `halted_q` 鎖存，停住 |

`halt`、`fault`、`fault_cause` 在出事的那個週期就以組合邏輯拉起，並在 posedge 鎖存，之後一直維持到 reset。

Program Exit 是 CPU 唯一自己解碼的 MMIO 位址（規格決議 D1），這樣 `cpu_top` 的 port 不需要多一條「Host 通知停機」的輸入。

## 5. 設計上的考量

| 決定 | 理由 |
|---|---|
| 單週期，不做 pipeline | 規格第 2、18 節；每週期一條指令，trace 與 Timer（以指令數計時）最單純 |
| Register file 帶非同步 reset | 規格 9.4 要求 reset 後所有暫存器為 0，兩邊模擬器才能逐行比對。代價是不能對應到 FPGA 的 RAM，面積較大 |
| 同一週期讀寫同一個暫存器時讀到舊值 | 單週期 CPU 的寫回在週期結束的 posedge 才生效，這正是正確行為，不需要 bypass |
| Decoder 對非法指令輸出全 0 控制訊號 | 防呆：就算頂層哪裡忘了用 `illegal` 擋，非法指令也不會寫暫存器或記憶體 |
| `dmem_wdata` 與 `tr_mem_wdata` 都把沒用到的 byte lane 補 0 | trace 格式（規格 13.3）要求補 0；匯流排也用同一個值，少一套邏輯 |
| 未對齊 load / store 不拉 `dmem_valid` | Host 不會看到一筆不合法的存取，也不必處理它 |
| 跳轉目標未對齊時，fault 記在跳轉指令上 | 依 RISC-V 官方規格（規格決議 D3） |

## 6. 關鍵路徑

Yosys 回報的最長組合路徑是 57 層 2 輸入邏輯閘，終點在 `tr_mem_wdata`。這條路徑走過整個週期：

```
PC → (Host 取指) → decoder → register file 讀取 → ALU 加法（位址）→ LSU 位移 → store 資料
```

load 指令還要再經過 Host 的組合讀取、LSU 擷取與擴展、write-back 多工器，最後回到 register file，所以實際上的週期時間由「取指 + 解碼 + 讀暫存器 + ALU + 資料記憶體 + 寫回」決定。這是單週期架構的本質；若要提高時脈，下一步會是做成 pipeline（不在第一階段範圍內）。

## 7. 驗證

| 層級 | 內容 | 結果 |
|---|---|---|
| Lint | 每個模組 `verilator --lint-only -Wall` | 0 個警告 |
| 模組 unit test | 6 個 testbench，各自用寫法不同的參考模型比對，約 144 萬筆檢查 | 全部通過 |
| CPU 程式測試 | `rtl/tests/*.S` 15 個組合語言程式：運算、跳轉、load/store、MMIO、停機、每種 fault，並比對指定的 trace 行 | 15 / 15 |
| 官方測試 | riscv-tests rv32ui（排除 `fence_i`、`ma_data`） | 41 / 41 |
| 綜合 | sv2v + Yosys：無 latch、無組合迴路、無多重驅動 | 通過 |

每一層都做過「故意改壞」檢查：在 RTL 裡注入錯誤，確認對應的測試會失敗。詳細的執行方式見 README 的「硬體測試」一節。
