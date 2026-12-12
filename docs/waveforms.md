# 模擬波形

本文件用兩段短程式的波形，展示 CPU 在每個時脈週期裡做了什麼。圖由 `make waves` 從實際模擬產生，產生時也會自動檢查圖中的關鍵數值（見第 4 節），所以圖和 RTL 的行為一定一致。

介面與時序的文字說明見 [cpu_interface.md](cpu_interface.md)，內部結構見 [cpu_architecture.md](cpu_architecture.md)。

## 怎麼讀這兩張圖

- 虛線是時脈的上升緣（週期 10 ns）。兩條虛線之間是一個週期，也就是一條指令。
- 每個週期內，訊號在上升緣之後就穩定；Host 在週期中間取樣（規格 12）。
- 一個週期的結果（寫回暫存器、store、PC 更新）在**下一個**上升緣才生效。
- 藍底的值是這條指令實際用到的；灰底的值雖然存在，但沒有被使用。例如 `rf_we` = 0 時的 `wb_data`，或 `dmem_valid` = 0 時的 `dmem_addr`。
- `(asm)` 列是 `pc` 對應的反組譯，不是硬體訊號。

| 訊號 | 意義 |
|---|---|
| `pc`、`inst` | 目前的 PC，與 Host 回傳的指令字 |
| `alu_y` | ALU 結果：運算結果、記憶體位址或跳轉目標 |
| `take`、`next_pc` | 是否跳轉、下一個 PC |
| `rf_we`、`rd`、`wb_data` | 寫回：寫入致能、目的暫存器、寫入的值 |
| `dmem_*` | 資料埠，見 [cpu_interface.md](cpu_interface.md) 第 4 節 |
| `halt`、`fault`、`fault_cause` | 停機與錯誤狀態 |
| `tr_valid` | 這個週期有一條指令要寫進 trace |

## 1. 一般執行：`demo_basic`

程式：[rtl/wave/demo_basic.S](../rtl/wave/demo_basic.S)

![demo_basic waveform](img/wave_demo_basic.svg)

| PC | 指令 | 波形上看得到的事 |
|---|---|---|
| — | reset | `rst_n` = 0 時 `tr_valid` = 0；放開後第一個週期就執行 PC 0 |
| `00`–`08` | `addi`、`addi`、`add` | `rf_we` = 1，`wb_data` = `alu_y`（5、7、12） |
| `0c` | `lui x4, 0x1` | ALU 輸入 A 選 0，`wb_data` = `00001000` |
| `10` | `sw x3, 0(x4)` | `dmem_valid` = `dmem_we` = 1、`dmem_be` = `1111`、`dmem_wdata` = 12，`rf_we` = 0 |
| `14` | `lw x5, 0(x4)` | `dmem_we` = 0，Host 在同一個週期回傳 `dmem_rdata` = 12，接著寫進 x5 |
| `18` | `beq x5, x3, skip` | 條件成立：`take` = 1、`next_pc` = `20`，所以 PC `1c` 沒有被執行 |
| `20` | `jal x7, done` | `take` = 1、`next_pc` = `28`，同時把 `pc + 4` = `24` 寫進 x7 |
| `28` | `lui x8, 0x10040` | x8 = `10040000` |
| `2c` | `sw x0, 4(x8)` | 寫 Program Exit：store 照常送到匯流排，`halt` 在同一個週期拉起（綠色欄） |
| — | 之後 | `tr_valid` = 0、PC 停在 `2c`、`halt` 維持 1 |

## 2. Fault：`demo_fault`

程式：[rtl/wave/demo_fault.S](../rtl/wave/demo_fault.S)

![demo_fault waveform](img/wave_demo_fault.svg)

| PC | 指令 | 波形上看得到的事 |
|---|---|---|
| `00`–`08` | `lui`、`addi`、`sw` | 正常執行，`sw` 把 99 寫到 `0x1000` |
| `0c` | `lw x3, 2(x1)` | 位址 `0x1002` 沒有對齊到 4 byte：`fault` = 1、`fault_cause` = 2（紅色欄） |
| | | 同一個週期內：`dmem_valid` 保持 0（Host 看不到這筆存取）、`rf_we` = 0（x3 不寫） |
| — | 之後 | PC 停在 `0c`，`fault` 與 `fault_cause` 維持，`tr_valid` = 0 |

這張圖對應 trace 的最後一行：

```
0000000c 0020a183 0000000c 0 00000000 00000000 00000000 0 FAULT:2
```

## 3. 自己產生、自己看

```bash
cd rtl
make waves          # 產生 build/waves/*.vcd 與 docs/img/wave_*.svg，並檢查數值
gtkwave build/waves/demo_basic.vcd wave/cpu.gtkw
```

`wave/cpu.gtkw` 是 GTKWave 的訊號版面，把訊號分成 6 組：時脈 / reset、取指、執行、寫回、資料埠、狀態。它比上面的圖多了 `rs1_data`、`rs2_data`、`imm`、`imem_fault`、`dmem_fault`。

要看任何程式的波形，可以用波形版的模擬器：

```bash
make cpu_wave
./build/tb_cpu_wave/Vtb_cpu_wave +prog=<program.hex> +wave=<out.vcd> [+linger=2]
```

- `+linger=N`：halt 或 fault 之後再多跑 N 個週期，讓波形看得到 CPU 停住的樣子。預設是 0，也就是停住就結束。
- 一般的 `cpu_sim` 不輸出波形，速度不受影響。
- VCD 會記錄 CPU 內部所有訊號，包括 32 個暫存器（`u_regfile.regs`）。RAM 和 Framebuffer 太大，不會記錄。
- 長程式的 VCD 會很大，建議搭配 `+max=<指令數>` 使用。

## 4. 圖中的數值是怎麼檢查的

`rtl/wave/make_waves.py` 讀 VCD，在每條指令那個週期的中間取樣，並檢查以下各項：

- 執行到的 PC 順序完全正確，例如 `demo_basic` 沒有執行 `1c` 和 `24`。
- 關鍵週期的訊號值，例如 store 的 `dmem_be` / `dmem_wdata`、load 的 `dmem_rdata` / `wb_data`、跳轉的 `take` / `next_pc`、fault 的 `fault_cause` / `dmem_valid` / `rf_we`。
- 停住之後的週期裡，`tr_valid` 和 `dmem_valid` 為 0，PC、`halt`、`fault` 都不變。
- 模擬結束時印出的摘要行（`EXIT 0`、`FAULT 2 at 0000000c`）。

任一項不符，`make waves` 就會失敗。我們實際驗證過：把 LSU 的未對齊檢查關掉之後，`demo_fault` 有 10 項檢查失敗。
