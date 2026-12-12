// tb_cpu.sv — whole-CPU testbench: cpu_top + a SystemVerilog model of the host
//
// This is the hardware side's own testbench (H5). It plays the role that
// the Verilator C++ host (simulator/, software side) plays later:
//   - 16 MiB RAM at 0, 64 KiB framebuffer at 0x10000000      (spec 10)
//   - MMIO: Display Control, Keyboard (always 0 here), Timer,
//     Debug Output (printed to stdout), Program Exit           (spec 11)
//   - imem_fault / dmem_fault computed exactly as in spec 12.2
//   - commit trace written in the format of spec 13
//   - one summary line on stderr at the end (spec 12.4):
//       EXIT <code> | HALT ECALL | HALT EBREAK | FAULT <cause> at <pc> | TIMEOUT
//
// Usage:
//   Vtb_cpu +prog=<file.hex> [+trace=<trace.log>] [+max=<instructions>]
//           [+linger=<cycles>]       (keep clocking N cycles after halt/fault)
//   Vtb_cpu_wave ... [+wave=<file.vcd>]        (waveform build, `make cpu_wave`)
// <file.hex> holds one 32-bit little-endian word per line, loaded at address 0.
//
// Timing: the CPU's outputs are sampled at the negedge (middle of the cycle,
// after everything combinational has settled). The store and the
// instruction count are applied at the following posedge, the same edge on
// which the CPU updates its own state.
// Behavioral testbench code: blocking assignments in clocked blocks are intended.
/* verilator lint_off BLKSEQ */
module tb_cpu;

  // ---------------------------------------------------------------------------
  // DUT
  // ---------------------------------------------------------------------------
  logic        clk = 1'b0;
  logic        rst_n = 1'b0;
  logic [31:0] imem_addr, imem_rdata;
  logic        imem_fault;
  logic        dmem_valid, dmem_we;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic [3:0]  dmem_be;
  logic        dmem_fault;
  logic        halt, fault;
  logic [2:0]  fault_cause;
  logic        tr_valid;
  logic [31:0] tr_pc, tr_inst, tr_next_pc, tr_rd_wdata, tr_mem_addr, tr_mem_wdata;
  logic [4:0]  tr_rd;
  logic [3:0]  tr_mem_be;

  cpu_top dut (.*);

  always #5 clk = ~clk;   // 10 ns clock

  // ---------------------------------------------------------------------------
  // Memory map (spec 10)
  // ---------------------------------------------------------------------------
  localparam logic [31:0] RAM_END    = 32'h0100_0000;
  localparam logic [31:0] FB_BASE    = 32'h1000_0000;
  localparam logic [31:0] FB_END     = 32'h1001_0000;
  localparam logic [31:0] DISP_ADDR  = 32'h1001_0000;
  localparam logic [31:0] KEY_ADDR   = 32'h1002_0000;
  localparam logic [31:0] TIMER_ADDR = 32'h1003_0000;
  localparam logic [31:0] DEBUG_ADDR = 32'h1004_0000;
  localparam logic [31:0] EXIT_ADDR  = 32'h1004_0004;

  localparam int RAM_WORDS = 1 << 22;   // 16 MiB
  localparam int FB_WORDS  = 1 << 14;   // 64 KiB
  localparam int STDERR    = 32'h8000_0002;

  logic [31:0] ram [RAM_WORDS];
  logic [31:0] fb  [FB_WORDS];

  longint unsigned instret   = 0;          // committed instructions so far
  longint unsigned max_insts = 1_000_000;
  int              trace_fd  = 0;
  int              frames    = 0;

  function automatic logic is_mmio(logic [31:0] a);
    return a == DISP_ADDR || a == KEY_ADDR || a == TIMER_ADDR ||
           a == DEBUG_ADDR || a == EXIT_ADDR;
  endfunction

  // ---------------------------------------------------------------------------
  // Combinational host side of the buses (spec 12.2)
  // ---------------------------------------------------------------------------
  assign imem_fault = (imem_addr >= RAM_END);
  assign imem_rdata = ram[imem_addr[23:2]];

  always_comb begin
    dmem_fault = 1'b0;
    dmem_rdata = 32'b0;
    if (dmem_valid) begin
      if (dmem_addr < RAM_END) begin
        dmem_rdata = ram[dmem_addr[23:2]];
      end else if (dmem_addr >= FB_BASE && dmem_addr < FB_END) begin
        dmem_rdata = fb[dmem_addr[15:2]];
      end else if (is_mmio(dmem_addr)) begin
        if (dmem_be != 4'b1111)           dmem_fault = 1'b1;     // LW/SW only
        else if (dmem_addr == TIMER_ADDR) dmem_rdata = 32'(instret / 10000);
        else                              dmem_rdata = 32'b0;    // keyboard idle, write-only regs read 0
      end else begin
        dmem_fault = 1'b1;                                       // unmapped
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Stores and their side effects (applied at the posedge)
  // ---------------------------------------------------------------------------
  task automatic host_write(logic [31:0] a, logic [3:0] be, logic [31:0] d);
    if (a < RAM_END) begin
      for (int i = 0; i < 4; i++)
        if (be[i]) ram[a[23:2]][8*i +: 8] = d[8*i +: 8];
    end else if (a >= FB_BASE && a < FB_END) begin
      for (int i = 0; i < 4; i++)
        if (be[i]) fb[a[15:2]][8*i +: 8] = d[8*i +: 8];
    end else if (a == DEBUG_ADDR) begin
      $write("%c", d[7:0]);
      $fflush();
    end else if (a == DISP_ADDR) begin
      if (d == 32'd1) frames++;
    end
    // KEY / TIMER: writes ignored. EXIT: reported by the summary line.
  endtask

  // ---------------------------------------------------------------------------
  // Sample at negedge, apply at posedge
  // ---------------------------------------------------------------------------
  logic        pend_commit = 1'b0;
  logic        pend_write  = 1'b0;
  logic        pend_stop   = 1'b0;
  logic [31:0] pend_addr, pend_data;
  logic [3:0]  pend_be;
  string       summary;

  always @(negedge clk) begin
    pend_commit = 1'b0;
    pend_write  = 1'b0;
    pend_stop   = 1'b0;
    if (tr_valid) begin   // tr_valid is 0 during reset
      string status;
      if (fault)     status = $sformatf("FAULT:%0d", fault_cause);
      else if (halt) status = "HALT";
      else           status = "OK";

      if (trace_fd != 0)
        $fdisplay(trace_fd, "%08h %08h %08h %0d %08h %08h %08h %0d %s",
                  tr_pc, tr_inst, tr_next_pc, tr_rd, tr_rd_wdata,
                  tr_mem_addr, tr_mem_wdata, tr_mem_be, status);

      pend_commit = !fault;
      pend_write  = dmem_valid && dmem_we && !dmem_fault;
      pend_addr   = dmem_addr;
      pend_data   = dmem_wdata;
      pend_be     = dmem_be;
      pend_stop   = halt || fault;

      if (fault)
        summary = $sformatf("FAULT %0d at %08h", fault_cause, tr_pc);
      else if (halt && tr_mem_be != 4'b0 && tr_mem_addr == EXIT_ADDR)
        summary = $sformatf("EXIT %0d", tr_mem_wdata);
      else if (halt)
        summary = (tr_inst == 32'h0010_0073) ? "HALT EBREAK" : "HALT ECALL";
    end
  end

  task automatic finish_sim(string line);
    $fdisplay(STDERR, "%s", line);
    if (trace_fd != 0) $fclose(trace_fd);
    $finish;
  endtask

  // +linger=<N>: after halt/fault keep the clock running N more cycles before
  // finishing, so waveforms show that the CPU stays stopped. Default 0.
  int linger   = 0;
  bit stopping = 1'b0;

  always @(posedge clk) begin
    if (pend_write)  host_write(pend_addr, pend_be, pend_data);
    if (pend_commit) instret++;
    if (stopping) begin
      if (linger <= 1) finish_sim(summary);
      linger--;
    end else if (pend_stop) begin
      if (linger == 0) finish_sim(summary);
      stopping = 1'b1;
    end else if (instret >= max_insts) finish_sim("TIMEOUT");
  end

  // ---------------------------------------------------------------------------
  // Setup
  // ---------------------------------------------------------------------------
  initial begin
    string prog_file, trace_file;

    for (int i = 0; i < RAM_WORDS; i++) ram[i] = 32'b0;
    for (int i = 0; i < FB_WORDS;  i++) fb[i]  = 32'b0;

    if (!$value$plusargs("prog=%s", prog_file))
      $fatal(1, "usage: Vtb_cpu +prog=<file.hex> [+trace=<file>] [+max=<N>]");
    $readmemh(prog_file, ram);

    if ($value$plusargs("trace=%s", trace_file)) begin
      trace_fd = $fopen(trace_file, "w");
      if (trace_fd == 0) $fatal(1, "cannot open trace file %s", trace_file);
    end
    void'($value$plusargs("max=%d", max_insts));
    void'($value$plusargs("linger=%d", linger));

`ifdef WAVES
    // Waveform dump (build with `make cpu_wave`, which defines WAVES and
    // passes --trace). RAM and framebuffer are far larger than
    // --trace-max-array, so they are left out of the dump automatically.
    begin
      string wave_file;
      if ($value$plusargs("wave=%s", wave_file)) begin
        $dumpfile(wave_file);
        $dumpvars(0, tb_cpu);
      end
    end
`endif

    // Release reset just after a posedge, so the first instruction gets a
    // full cycle (sampled at the next negedge, committed at the next posedge).
    #6 rst_n = 1'b1;
  end

endmodule
