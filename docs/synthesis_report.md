# CPU 可綜合性檢查報告（H5）

- 對象：`rtl/cpu_top.sv` 與其下所有模組（RV32I 單週期 CPU，不含 Host 端記憶體）
- 日期：2026-12-11
- 重現方式：在 `rtl/` 執行 `make synth`，輸出在 `rtl/build/synth/`

## 1. 結論

| 檢查項目 | 結果 |
|---|---|
| Verilator lint（`--lint-only -Wall`，7 個模組各自為 top） | 0 個警告 |
| Yosys 讀入與 hierarchy 解析 | 通過，7 個模組全部找到 |
| 推論出 latch | **0 個**（`select -assert-none t:$dlatch ...`） |
| 組合迴路、多重驅動、未驅動訊號 | **0 個問題**（`check -assert`） |
| 映射到 Xilinx 7-series | 成功（僅資源估計，無時序分析） |

整顆 CPU 可以完整綜合成邏輯閘與正反器，沒有 latch、組合迴路或驅動衝突。

## 2. 工具與流程

| 工具 | 版本 | 用途 |
|---|---|---|
| sv2v | v0.0.13 | SystemVerilog → Verilog-2005（Yosys 0.33 不支援 package import 與 `inside`） |
| Yosys | 0.33 | 綜合、結構檢查、資源統計 |
| Verilator | 5.020 | lint |

流程（`rtl/Makefile` 的 `synth` 目標）：

1. `sv2v` 把 `rv32_pkg.sv` 與 7 個模組轉成一個 `build/synth/cpu_top.v`。
2. `synth/synth.ys`：`hierarchy -check` → `proc` 後斷言沒有 latch → 各模組統計 → `synth -flatten` → `check -assert` → 統計、最長路徑、輸出 netlist。
3. `synth/synth_xilinx.ys`：`synth_xilinx -flatten` 估計 FPGA 資源。

任一檢查失敗時 `make synth` 會以錯誤結束。為確認檢查有效，我們刻意製造兩種錯誤：

| 故意加入的錯誤 | `make synth` 的反應 |
|---|---|
| ALU 的 `case` 拿掉 `default`（產生 latch） | 失敗：`Assertion failed: selection is not empty: t:$dlatch ...`，指向 `alu` |
| ALU 的輸入 A 接回 ALU 自己的輸出（組合迴路） | 失敗：`found logic loop in module cpu_top` |

## 3. 通用邏輯閘結果（`synth -flatten`）

| 項目 | 數量 |
|---|---|
| 總 cell 數 | 8,372 |
| 正反器（`$_DFFE_PN0P_`：非同步低電位 reset、帶 enable） | 1,029 |
| 組合邏輯閘 | 7,343 |
| 最長組合路徑（2 輸入閘層數，`ltp -noff`） | 57 層 |

正反器 1,029 個的組成：

| 來源 | 位元數 |
|---|---|
| Register file x1–x31（x0 恆為 0，被綜合器移除） | 31 × 32 = 992 |
| PC | 32 |
| halted、faulted | 2 |
| fault cause | 3 |
| **合計** | **1,029** |

邏輯閘組成：`ANDNOT` 3,271、`OR` 2,417、`MUX` 666、`NOT` 235、`NOR` 222、`ORNOT` 171、`AND` 122、`XOR` 110、`NAND` 81、`XNOR` 48。

最長路徑的終點在 `tr_mem_wdata`：取指 → 解碼 → 讀 register file → ALU 算位址 → LSU 依 byte lane 擺放 store 資料。這符合單週期 CPU 的預期：一個週期內要走完整條 datapath。

## 4. 各模組規模（flatten 前，粗粒度 cell）

| 模組 | cell 數 | 說明 |
|---|---|---|
| regfile | 163 | 31 個 32-bit 暫存器與兩個讀取埠的多工器 |
| decoder | 84 | 合法編碼表與控制訊號 |
| cpu_top（本身） | 82 | PC、next-PC、fault 優先順序、trace 輸出 |
| alu | 21 | |
| lsu | 16 | |
| branch_unit | 13 | |
| imm_gen | 6 | |

Register file 是面積最大的部分。它有非同步 reset 要把所有暫存器清成 0（規格 9.4），因此不能對應到 FPGA 的 LUT-RAM 或 Block RAM，Yosys 會提示 `Replacing memory \regs with list of registers`。這是預期的行為，不是錯誤。

## 5. FPGA 資源估計（Xilinx 7-series，`synth_xilinx`）

| 資源 | 數量 |
|---|---|
| LUT（LUT1–LUT6 合計） | 2,087（LUT6 869、LUT5 238、LUT4 317、LUT3 318、LUT2 268、LUT1 77） |
| 正反器（FDCE） | 1,029 |
| CARRY4 | 42 |
| MUXF7 / MUXF8 | 427 / 73（主要是 register file 的讀取多工器） |
| I/O buffer | IBUF 68、OBUF 309（`cpu_top` 的 port 數，含 trace 輸出） |

Yosys 另外列出 1,062 個 `INV`，來自低電位 reset 與 enable 的極性轉換；實際的廠商工具通常會把它們吸收進 FF 或 LUT，因此沒有算進 LUT 總數。

以 Artix-7 XC7A35T（約 20,800 LUT、41,600 FF）為例，這顆 CPU 大約佔 10% 的 LUT 與 2.5% 的 FF。第一階段不做 FPGA 實作（規格 2、19），這裡只用來說明設計可以對應到真實硬體。

## 6. 限制

- Yosys 不做時序分析，所以這份報告沒有最高時脈頻率，只有邏輯層數可以參考。
- `synth_xilinx` 的結果是綜合後、place & route 前的估計值，實際數字以 Vivado 為準。
- 綜合的對象只有 CPU。RAM、Framebuffer 和 MMIO 依規格 12 由 Host 提供，不在綜合範圍內。
