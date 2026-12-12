// cpu_top.sv — RV32I single-cycle CPU top (docs/spec.md section 12)
//
// The port list is part of the shared spec (12.1). Do not change it
// without agreement from both hardware and software owners.
//
// One instruction per clock cycle. During a cycle everything is
// combinational: fetch -> decode -> register read -> ALU / branch / LSU ->
// fault check -> write-back value and trace outputs. On the posedge the
// register file, the PC and the halt/fault flags update, and the host
// performs the store (if any).
//
// Fault priority for one instruction (spec 9.3):
//   fetch access (4) > illegal (0) > misaligned target (1)
//   > misaligned load/store (2/3) > data access (4)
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
  import rv32_pkg::*;

  localparam logic [31:0] EXIT_ADDR = 32'h1004_0004;   // Program Exit (spec 11.6)

  localparam logic [2:0] CAUSE_ILLEGAL    = 3'd0;
  localparam logic [2:0] CAUSE_MIS_TARGET = 3'd1;
  localparam logic [2:0] CAUSE_MIS_LOAD   = 3'd2;
  localparam logic [2:0] CAUSE_MIS_STORE  = 3'd3;
  localparam logic [2:0] CAUSE_ACCESS     = 3'd4;

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------
  logic [31:0] pc;
  logic        halted_q;
  logic        faulted_q;
  logic [2:0]  cause_q;

  // The CPU executes one instruction in every cycle where it is running.
  logic running;
  assign running = rst_n && !halted_q && !faulted_q;

  // ---------------------------------------------------------------------------
  // Fetch and decode
  // ---------------------------------------------------------------------------
  logic [31:0] inst;
  logic [2:0]  funct3;
  logic [4:0]  rs1_addr, rs2_addr, rd_addr;
  ctrl_t       ctrl;

  assign imem_addr = pc;
  assign inst      = imem_rdata;
  assign funct3    = inst[14:12];
  assign rd_addr   = inst[11:7];
  assign rs1_addr  = inst[19:15];
  assign rs2_addr  = inst[24:20];

  decoder u_decoder (.inst(inst), .ctrl(ctrl));

  // The decoded instruction is only meaningful if the fetch succeeded and
  // the encoding is legal.
  logic inst_ok;
  assign inst_ok = running && !imem_fault && !ctrl.illegal;

  // ---------------------------------------------------------------------------
  // Register file, immediate, ALU, branch
  // ---------------------------------------------------------------------------
  logic [31:0] rs1_data, rs2_data, imm, alu_a, alu_b, alu_y, wb_data;
  logic        rf_we;
  logic        br_taken;

  regfile u_regfile (
    .clk      (clk),
    .rst_n    (rst_n),
    .rs1_addr (rs1_addr),
    .rs2_addr (rs2_addr),
    .rs1_data (rs1_data),
    .rs2_data (rs2_data),
    .we       (rf_we),
    .rd_addr  (rd_addr),
    .rd_data  (wb_data)
  );

  imm_gen u_imm_gen (.inst(inst), .sel(ctrl.imm_type), .imm(imm));

  always_comb begin
    case (ctrl.a_sel)
      A_PC:    alu_a = pc;
      A_ZERO:  alu_a = 32'b0;
      default: alu_a = rs1_data;
    endcase
  end
  assign alu_b = (ctrl.b_sel == B_IMM) ? imm : rs2_data;

  alu u_alu (.a(alu_a), .b(alu_b), .op(ctrl.alu_op), .y(alu_y));

  branch_unit u_branch (.rs1(rs1_data), .rs2(rs2_data), .funct3(funct3), .taken(br_taken));

  // ---------------------------------------------------------------------------
  // Next PC
  // ---------------------------------------------------------------------------
  logic [31:0] pc_plus4, target, next_pc;
  logic        take;

  assign pc_plus4 = pc + 32'd4;
  assign target   = ctrl.jalr ? {alu_y[31:1], 1'b0} : alu_y;   // JALR clears bit 0
  assign take     = ctrl.jal | ctrl.jalr | (ctrl.branch & br_taken);
  assign next_pc  = take ? target : pc_plus4;

  // ---------------------------------------------------------------------------
  // Load / store
  // ---------------------------------------------------------------------------
  logic [31:0] lsu_word_addr, lsu_wdata, load_data;
  logic [3:0]  lsu_be;
  logic        lsu_misaligned;
  logic        is_mem;

  lsu u_lsu (
    .addr       (alu_y),
    .funct3     (funct3),
    .store_data (rs2_data),
    .rdata      (dmem_rdata),
    .word_addr  (lsu_word_addr),
    .be         (lsu_be),
    .wdata      (lsu_wdata),
    .misaligned (lsu_misaligned),
    .load_data  (load_data)
  );

  assign is_mem = ctrl.mem_read | ctrl.mem_write;

  // Only an aligned load/store of a legal, fetched instruction reaches the bus.
  assign dmem_valid = inst_ok && is_mem && !lsu_misaligned;
  assign dmem_we    = dmem_valid && ctrl.mem_write;
  assign dmem_addr  = dmem_valid ? lsu_word_addr : 32'b0;
  assign dmem_be    = dmem_valid ? lsu_be        : 4'b0;
  assign dmem_wdata = dmem_we    ? lsu_wdata     : 32'b0;

  // ---------------------------------------------------------------------------
  // Faults (spec 9.2 / 9.3)
  // ---------------------------------------------------------------------------
  logic       fault_now;
  logic [2:0] cause_now;

  always_comb begin
    fault_now = 1'b1;
    cause_now = 3'd0;
    if (!running)                             fault_now = 1'b0;
    else if (imem_fault)                      cause_now = CAUSE_ACCESS;
    else if (ctrl.illegal)                    cause_now = CAUSE_ILLEGAL;
    else if (take && target[1])               cause_now = CAUSE_MIS_TARGET;
    else if (ctrl.mem_read  && lsu_misaligned) cause_now = CAUSE_MIS_LOAD;
    else if (ctrl.mem_write && lsu_misaligned) cause_now = CAUSE_MIS_STORE;
    else if (dmem_valid && dmem_fault)        cause_now = CAUSE_ACCESS;
    else                                      fault_now = 1'b0;
  end

  // ---------------------------------------------------------------------------
  // Commit, halt, write-back
  // ---------------------------------------------------------------------------
  logic commit;       // this instruction completes (it may still halt)
  logic exit_store;   // SW to Program Exit (spec 11.6, decision D1)
  logic halt_now;

  assign commit     = running && !fault_now;
  assign exit_store = ctrl.mem_write && (funct3 == 3'b010) && (alu_y == EXIT_ADDR);
  assign halt_now   = commit && (ctrl.sys_halt || exit_store);

  assign rf_we = commit && ctrl.reg_we;

  always_comb begin
    case (ctrl.wb_sel)
      WB_MEM:  wb_data = load_data;
      WB_PC4:  wb_data = pc_plus4;
      default: wb_data = alu_y;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pc        <= 32'h0000_0000;
      halted_q  <= 1'b0;
      faulted_q <= 1'b0;
      cause_q   <= 3'd0;
    end else begin
      if (commit && !halt_now) pc <= next_pc;   // halt/fault: PC stays put
      if (halt_now)  halted_q <= 1'b1;
      if (fault_now) begin
        faulted_q <= 1'b1;
        cause_q   <= cause_now;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Status outputs: asserted in the offending cycle, then held until reset
  // ---------------------------------------------------------------------------
  assign halt        = halted_q  | halt_now;
  assign fault       = faulted_q | fault_now;
  assign fault_cause = faulted_q ? cause_q : cause_now;

  // ---------------------------------------------------------------------------
  // Commit trace (spec 13)
  // ---------------------------------------------------------------------------
  logic tr_wb, tr_store;
  assign tr_wb    = commit && ctrl.reg_we && (rd_addr != 5'd0);
  assign tr_store = commit && ctrl.mem_write;

  assign tr_valid     = running;
  assign tr_pc        = pc;
  assign tr_inst      = imem_fault ? 32'b0 : inst;
  assign tr_next_pc   = (fault_now || halt_now) ? pc : next_pc;
  assign tr_rd        = tr_wb    ? rd_addr       : 5'd0;
  assign tr_rd_wdata  = tr_wb    ? wb_data       : 32'b0;
  assign tr_mem_addr  = tr_store ? lsu_word_addr : 32'b0;
  assign tr_mem_wdata = tr_store ? lsu_wdata     : 32'b0;
  assign tr_mem_be    = tr_store ? lsu_be        : 4'b0;

endmodule
