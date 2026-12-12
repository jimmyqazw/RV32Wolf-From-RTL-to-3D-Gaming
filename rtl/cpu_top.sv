// cpu_top.sv — RV32I single-cycle CPU top (docs/spec.md section 12)
//
// The port list below is part of the shared spec (12.1). Do not change it
// without agreement from both hardware and software owners.
//
// STATUS: skeleton only. All outputs are tied off so the Verilator host
// (simulator/) can already be built against this interface. The datapath
// will be filled in on later hw/... branches.
module cpu_top (
  input  logic        clk,
  input  logic        rst_n,             // async reset, active low; PC = 0 after reset

  // Instruction port (combinational read)
  output logic [31:0] imem_addr,         // = current PC
  input  logic [31:0] imem_rdata,
  input  logic        imem_fault,        // host: imem_addr >= 0x01000000 -> cause 4

  // Data port (combinational read, write on posedge)
  output logic        dmem_valid,        // load or store this cycle
  output logic        dmem_we,           // 1 = store, 0 = load
  output logic [31:0] dmem_addr,         // word-aligned
  output logic [3:0]  dmem_be,           // byte enable, valid for loads and stores
  output logic [31:0] dmem_wdata,        // data already placed on byte lanes
  input  logic [31:0] dmem_rdata,        // whole aligned word
  input  logic        dmem_fault,        // host: unmapped address or bad MMIO width -> cause 4

  // Status
  output logic        halt,
  output logic        fault,
  output logic [2:0]  fault_cause,       // 0 illegal, 1 misaligned target, 2 misaligned load,
                                         // 3 misaligned store, 4 access fault, 5-7 reserved

  // Commit trace
  output logic        tr_valid,
  output logic [31:0] tr_pc,
  output logic [31:0] tr_inst,
  output logic [31:0] tr_next_pc,
  output logic [4:0]  tr_rd,             // 0 = no write-back
  output logic [31:0] tr_rd_wdata,
  output logic [31:0] tr_mem_addr,
  output logic [31:0] tr_mem_wdata,
  output logic [3:0]  tr_mem_be          // 0 = no store
);

  // ---------------------------------------------------------------------------
  // TODO: datapath. Until then every output is tied to 0.
  // ---------------------------------------------------------------------------

  /* verilator lint_off UNUSEDSIGNAL */
  logic unused;
  assign unused = &{1'b0, clk, rst_n, imem_rdata, imem_fault, dmem_rdata, dmem_fault};
  /* verilator lint_on UNUSEDSIGNAL */

  assign imem_addr    = 32'h0000_0000;

  assign dmem_valid   = 1'b0;
  assign dmem_we      = 1'b0;
  assign dmem_addr    = 32'h0000_0000;
  assign dmem_be      = 4'b0000;
  assign dmem_wdata   = 32'h0000_0000;

  assign halt         = 1'b0;
  assign fault        = 1'b0;
  assign fault_cause  = 3'd0;

  assign tr_valid     = 1'b0;
  assign tr_pc        = 32'h0000_0000;
  assign tr_inst      = 32'h0000_0000;
  assign tr_next_pc   = 32'h0000_0000;
  assign tr_rd        = 5'd0;
  assign tr_rd_wdata  = 32'h0000_0000;
  assign tr_mem_addr  = 32'h0000_0000;
  assign tr_mem_wdata = 32'h0000_0000;
  assign tr_mem_be    = 4'b0000;

endmodule
