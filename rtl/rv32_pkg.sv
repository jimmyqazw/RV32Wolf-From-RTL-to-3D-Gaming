// rv32_pkg.sv — shared types for the RV32I CPU (internal to rtl/, not part of the spec interface)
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

  /* verilator lint_off UNUSEDPARAM */
  localparam int IMM_NUM_TYPES = 5;
  /* verilator lint_on UNUSEDPARAM */

  // Number of ALU ops (used by testbenches to iterate over every op)
  /* verilator lint_off UNUSEDPARAM */
  localparam int ALU_NUM_OPS = 10;
  /* verilator lint_on UNUSEDPARAM */

endpackage
