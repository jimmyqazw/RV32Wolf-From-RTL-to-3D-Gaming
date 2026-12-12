// rv32_pkg.sv — shared types for the RV32I CPU (internal to rtl/, not part of the spec interface)
//
// Not every module uses every constant here, so UNUSEDPARAM is disabled for
// the whole package (it is a shared constant table, not logic).
/* verilator lint_off UNUSEDPARAM */
package rv32_pkg;

  // ALU operation select
  typedef enum logic [3:0] {
    ALU_ADD  = 4'd0,
    ALU_SUB  = 4'd1,
    ALU_SLL  = 4'd2,
    ALU_SLT  = 4'd3,
    ALU_SLTU = 4'd4,
    ALU_XOR  = 4'd5,
    ALU_SRL  = 4'd6,
    ALU_SRA  = 4'd7,
    ALU_OR   = 4'd8,
    ALU_AND  = 4'd9
  } alu_op_e;

  // Immediate format select (RISC-V unprivileged spec, 2.3 Immediate Encoding Variants)
  typedef enum logic [2:0] {
    IMM_I = 3'd0,   // OP-IMM, LOAD, JALR
    IMM_S = 3'd1,   // STORE
    IMM_B = 3'd2,   // BRANCH
    IMM_U = 3'd3,   // LUI, AUIPC
    IMM_J = 3'd4    // JAL
  } imm_type_e;

  // Number of immediate formats / ALU ops (testbenches iterate over them)
  localparam int IMM_NUM_TYPES = 5;
  localparam int ALU_NUM_OPS   = 10;

  // ---------------------------------------------------------------------------
  // Opcodes (inst[6:0])
  // ---------------------------------------------------------------------------
  localparam logic [6:0] OPC_LUI      = 7'b0110111;
  localparam logic [6:0] OPC_AUIPC    = 7'b0010111;
  localparam logic [6:0] OPC_JAL      = 7'b1101111;
  localparam logic [6:0] OPC_JALR     = 7'b1100111;
  localparam logic [6:0] OPC_BRANCH   = 7'b1100011;
  localparam logic [6:0] OPC_LOAD     = 7'b0000011;
  localparam logic [6:0] OPC_STORE    = 7'b0100011;
  localparam logic [6:0] OPC_OP_IMM   = 7'b0010011;
  localparam logic [6:0] OPC_OP       = 7'b0110011;
  localparam logic [6:0] OPC_MISC_MEM = 7'b0001111;
  localparam logic [6:0] OPC_SYSTEM   = 7'b1110011;

  localparam logic [31:0] INST_ECALL  = 32'h0000_0073;
  localparam logic [31:0] INST_EBREAK = 32'h0010_0073;

  // ---------------------------------------------------------------------------
  // Control signals produced by the decoder
  // ---------------------------------------------------------------------------
  typedef enum logic [1:0] {
    A_RS1  = 2'd0,
    A_PC   = 2'd1,
    A_ZERO = 2'd2
  } alu_a_sel_e;

  typedef enum logic {
    B_RS2 = 1'b0,
    B_IMM = 1'b1
  } alu_b_sel_e;

  typedef enum logic [1:0] {
    WB_ALU = 2'd0,   // ALU result
    WB_MEM = 2'd1,   // load data (after extract + extend)
    WB_PC4 = 2'd2    // pc + 4 (JAL / JALR)
  } wb_sel_e;

  // How the ALU is used per instruction class:
  //   LUI     0 + immU            AUIPC  pc + immU
  //   JAL     pc + immJ  (target) JALR   rs1 + immI (target, bit0 cleared in top)
  //   BRANCH  pc + immB  (target) LOAD/STORE  rs1 + imm (address)
  //   OP-IMM  rs1 op immI         OP     rs1 op rs2
  //
  // An illegal instruction has illegal=1 and EVERY other field 0, so it has
  // no side effects even if the top level forgets to gate something.
  typedef struct packed {
    logic       illegal;
    logic       reg_we;     // writes rd (top still ignores rd == x0)
    alu_op_e    alu_op;
    alu_a_sel_e a_sel;
    alu_b_sel_e b_sel;
    imm_type_e  imm_type;
    wb_sel_e    wb_sel;
    logic       mem_read;   // LB/LH/LW/LBU/LHU (width/sign from funct3)
    logic       mem_write;  // SB/SH/SW         (width from funct3)
    logic       branch;     // conditional branch (condition from funct3)
    logic       jal;
    logic       jalr;
    logic       sys_halt;   // ECALL / EBREAK
  } ctrl_t;

endpackage
/* verilator lint_on UNUSEDPARAM */
