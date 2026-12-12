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

  // Number of ALU ops (used by testbenches to iterate over every op)
  /* verilator lint_off UNUSEDPARAM */
  localparam int ALU_NUM_OPS = 10;
  /* verilator lint_on UNUSEDPARAM */

endpackage
