# CPU 介面文件（`cpu_top`）

本文件給要把 CPU 接起來的人看，例如 Verilator Host（`simulator/`）。規格的正式定義在 [spec.md](spec.md) 第 12、13 節；這裡把它整理成接線與時序的角度，並以實際的 RTL 行為為例。CPU 內部結構見 [cpu_architecture.md](cpu_architecture.md)。

## 1. Port 一覽

| Port | 方向 | 寬度 | 類型 | 說明 |
|---|---|---|---|---|
| `clk` | in | 1 | | 時脈，所有狀態在 posedge 更新 |
| `rst_n` | in | 1 | 非同步 | 低電位 reset。拉低時立刻清除 PC、x1–x31、halt、fault |
| `imem_addr` | out | 32 | 暫存器輸出 | = 目前的 PC，整個週期穩定 |
| `imem_rdata` | in | 32 | 組合 | `imem_addr` 處的指令字（little-endian） |
| `imem_fault` | in | 1 | 組合 | Host 判斷：`imem_addr >= 0x01000000` 時為 1 |
| `dmem_valid` | out | 1 | 組合 | 這個週期有 load 或 store 送到匯流排 |
| `dmem_we` | out | 1 | 組合 | 1 = store、0 = load；只在 `dmem_valid` = 1 時有意義 |
| `dmem_addr` | out | 32 | 組合 | 對齊到 word 的位址（低 2 bit 為 0）；`dmem_valid` = 0 時為 0 |
| `dmem_be` | out | 4 | 組合 | byte enable，**load 與 store 都有效** |
| `dmem_wdata` | out | 32 | 組合 | store 資料，已擺在對應的 byte lane，其他 lane 為 0 |
| `dmem_rdata` | in | 32 | 組合 | 整個對齊 word 的內容，CPU 自己取出需要的 byte |
| `dmem_fault` | in | 1 | 組合 | Host 判斷：未對應位址或 MMIO 寬度不合法 |
| `halt` | out | 1 | 組合 + 鎖存 | 停機（ECALL、EBREAK、寫 Program Exit） |
| `fault` | out | 1 | 組合 + 鎖存 | 發生 fault |
| `fault_cause` | out | 3 | 組合 + 鎖存 | 0 非法指令、1 未對齊跳轉目標、2 未對齊 load、3 未對齊 store、4 存取錯誤 |
| `tr_valid` | out | 1 | 組合 | 這個週期有一條指令要寫進 trace |
| `tr_pc` … `tr_mem_be` | out | — | 組合 | commit trace 欄位，見第 5 節 |

「組合」的輸出在 posedge 之後經過組合邏輯延遲才穩定。Host 應在週期中間（例如 negedge）或 posedge 之前取樣。

## 2. 每個週期的時序

實際的波形見 [waveforms.md](waveforms.md)。

```
            ┌───┐   ┌───┐   ┌───┐   ┌───┐
clk      ───┘   └───┘   └───┘   └───┘   └───
               ▲       ▲       ▲       ▲
               │posedge│       │       │
PC/imem_addr ══╪═ I0 ══╪═ I1 ══╪═ I2 ══╪═
dmem_*, tr_* ══╪═ I0 ══╪═ I1 ══╪═ I2 ══╪═   （組合，隨 PC 改變）
               │       │       │
               └ 第 n 個 posedge：寫回 I(n-1) 的 rd、更新 PC、Host 執行 I(n-1) 的 store
```

一個週期內 Host 要做的事：

1. **組合地**提供 `imem_rdata` 與 `imem_fault`（依 `imem_addr`）。
2. `dmem_valid` = 1 時，**組合地**提供 `dmem_rdata` 與 `dmem_fault`（依 `dmem_addr`、`dmem_be`、`dmem_we`）。Timer 的值也在這時算出，見第 4 節。
3. 在 posedge 之前取樣 `tr_*`、`halt`、`fault`：`tr_valid` = 1 就輸出一行 trace。
4. 在 posedge：如果 `dmem_valid && dmem_we && !dmem_fault`，依 `dmem_be` 寫入記憶體，並執行 MMIO 的副作用（Debug 輸出字元、Display 更新、記錄 exit code）。
5. 如果第 3 步看到 `halt` 或 `fault`，處理完這個 posedge 就結束模擬。

> 注意：store 必須在 posedge 才寫入，不能在週期中間寫。如果一條 store 改寫了自己所在的指令字，提早寫入會讓同一個週期的解碼結果改變。

## 3. Reset

```
rst_n    ‾‾‾‾\______________/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾
clk      _/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_
PC         ?  │ 0            │ 0     │ 4   │ 8
tr_valid   ?  │ 0            │ 1 (I0)│ 1   │ 1
                             ▲ 放開 reset
```

- `rst_n` 拉低的瞬間（不必等時脈），PC = 0、x1–x31 = 0、`halt` = `fault` = 0。
- reset 期間 `tr_valid` = 0、`dmem_valid` = 0。
- 建議在 posedge 剛過之後放開 `rst_n`，讓第一條指令有完整的週期。`rtl/tb/tb_cpu.sv` 就是在 posedge 之後 1 ns 放開。

## 4. 資料埠細節

### 4.1 byte enable 與 byte lane

`off` = 有效位址的低 2 bit。

| 指令 | off = 0 | off = 1 | off = 2 | off = 3 |
|---|---|---|---|---|
| LB / LBU / SB | `0001` | `0010` | `0100` | `1000` |
| LH / LHU / SH | `0011` | 未對齊（cause 2/3） | `1100` | 未對齊 |
| LW / SW | `1111` | 未對齊 | 未對齊 | 未對齊 |

store 資料的擺放方式（以 `x5 = 0x123456ab`、位址 `0x00001000 + off` 為例）：

| 指令 | `dmem_addr` | `dmem_be` | `dmem_wdata` |
|---|---|---|---|
| `SB x5` 到 off 3 | `00001000` | `1000` | `ab000000` |
| `SH x5` 到 off 2 | `00001000` | `1100` | `56ab0000` |
| `SW x5` 到 off 0 | `00001000` | `1111` | `123456ab` |

未對齊的 load / store 不會出現在匯流排上：CPU 直接回報 cause 2 或 3，`dmem_valid` 保持 0。

### 4.2 Host 的 `dmem_fault` 邏輯（規格 12.2）

```
if      (addr <  0x01000000)                      fault = 0              // RAM
else if (addr >= 0x10000000 && addr < 0x10010000) fault = 0              // Framebuffer
else if (addr in {0x10010000, 0x10020000, 0x10030000,
                  0x10040000, 0x10040004})         fault = (be != 4'b1111) // MMIO 只允許 LW/SW
else                                              fault = 1              // 未對應
```

`imem_fault = (imem_addr >= 0x01000000)`：只有 RAM 可以取指。

### 4.3 MMIO 讀取值

| 位址 | 讀取值 |
|---|---|
| Keyboard `0x10020000` | 按鍵 bitmask（差分測試時來自預錄檔，規格 14.2） |
| Timer `0x10030000` | `floor(instret / 10000)`，`instret` = 這條 LW 之前已 commit 的指令數 |
| Display、Debug、Exit | 0 |

因為是單週期 CPU，`instret` 就是 reset 放開後、到這條指令之前已經 commit 的週期數（發生 fault 的那條不算）。

### 4.4 Program Exit 與 halt

CPU 自己認得「對 `0x10040004` 的 SW」：這條 SW 照常送到匯流排（`dmem_valid` = `dmem_we` = 1），Host 在 posedge 記錄 exit code；同一個週期 `halt` 拉起。Host 不需要另外通知 CPU 停機。

## 5. Commit trace 輸出

每個 `tr_valid` = 1 的週期輸出一行（規格 13）：

```
<tr_pc> <tr_inst> <tr_next_pc> <tr_rd> <tr_rd_wdata> <tr_mem_addr> <tr_mem_wdata> <tr_mem_be> <status>
```

`status` 由 Host 依 `fault`、`halt` 組出：`fault` = 1 → `FAULT:<fault_cause>`；否則 `halt` = 1 → `HALT`；否則 `OK`。

CPU 已經把各欄位整理成規格要求的格式，Host 只要照印：

| 欄位 | CPU 已處理的規則 |
|---|---|
| `tr_inst` | 取指失敗（`imem_fault`）時為 0 |
| `tr_next_pc` | fault 與 halt 時等於 `tr_pc` |
| `tr_rd` / `tr_rd_wdata` | 沒有寫回、rd = x0、或 fault 時都是 0 |
| `tr_mem_*` | 只有成功的 store 才有值（含寫唯讀暫存器被忽略的 store、寫 Exit 的 SW）；load 與 fault 時都是 0 |
| `tr_mem_wdata` | 沒用到的 byte lane 為 0 |

實際輸出範例（取自 `rtl/tests` 的測試）：

```
00000010 00a42023 00000014 0 00000000 00100000 8899aabb 15 OK      SW 到 RAM
00000064 00a32023 00000068 0 00000000 10020000 0000003f 15 OK      寫 Keyboard（被忽略，照樣記錄）
00000244 0002a023 00000244 0 00000000 10040004 00000000 15 HALT    寫 Program Exit
01000000 00000000 01000000 0 00000000 00000000 00000000 0 FAULT:4  取指超出 RAM
```

## 6. 停住之後

`halt` 或 `fault` 拉起之後的週期：

- `tr_valid` = 0、`dmem_valid` = 0，PC 不再改變。
- `halt`、`fault`、`fault_cause` 維持不變，直到 `rst_n` 再次拉低。
- `halt` 和 `fault` 不會同時為 1。

## 7. 參考實作

`rtl/tb/tb_cpu.sv` 是一個完整的 SystemVerilog Host 模型，照本文件實作了上面所有規則（記憶體、MMIO、fault 判斷、trace 輸出、結束摘要）。寫 C++ Verilator Host 時可以直接對照它：

```bash
cd rtl
make cpu_sim
./build/tb_cpu/Vtb_cpu +prog=<program.hex> +trace=<trace.log> [+max=<指令數>]
```

`<program.hex>` 是每行一個 32-bit word 的文字檔，從位址 0 開始載入。結束時 stderr 會印出一行摘要：`EXIT <code>`、`HALT ECALL`、`HALT EBREAK`、`FAULT <cause> at <pc>` 或 `TIMEOUT`（規格 12.4）。

## 8. 內部模組介面

給要修改 CPU 的人參考（不屬於共同規格，可以自由調整）。

| 模組 | 輸入 | 輸出 |
|---|---|---|
| `decoder` | `inst[31:0]` | `ctrl`（`rv32_pkg::ctrl_t`） |
| `regfile` | `clk`、`rst_n`、`rs1_addr`、`rs2_addr`、`we`、`rd_addr`、`rd_data` | `rs1_data`、`rs2_data` |
| `imm_gen` | `inst`、`sel`（`imm_type_e`） | `imm` |
| `alu` | `a`、`b`、`op`（`alu_op_e`） | `y` |
| `branch_unit` | `rs1`、`rs2`、`funct3` | `taken` |
| `lsu` | `addr`、`funct3`、`store_data`、`rdata` | `word_addr`、`be`、`wdata`、`misaligned`、`load_data` |
