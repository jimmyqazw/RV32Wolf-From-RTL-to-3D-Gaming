// alu.sv — RV32I arithmetic/logic unit (purely combinational)
//
// Covers ADD/SUB/SLL/SLT/SLTU/XOR/SRL/SRA/OR/AND and their immediate forms.
// Shift amount uses only b[4:0] (spec 9.1).
// SLT is signed, SLTU is unsigned (spec 9.1).
module alu (
  input  logic [31:0]       a,
  input  logic [31:0]       b,
  input  rv32_pkg::alu_op_e op,
  output logic [31:0]       y
);
  import rv32_pkg::*;

  logic [4:0] shamt;
  assign shamt = b[4:0];

  always_comb begin
    case (op)
      ALU_ADD:  y = a + b;
      ALU_SUB:  y = a - b;
      ALU_SLL:  y = a << shamt;
      ALU_SLT:  y = {31'b0, $signed(a) < $signed(b)};
      ALU_SLTU: y = {31'b0, a < b};
      ALU_XOR:  y = a ^ b;
      ALU_SRL:  y = a >> shamt;
      ALU_SRA:  y = $unsigned($signed(a) >>> shamt);
      ALU_OR:   y = a | b;
      ALU_AND:  y = a & b;
      default:  y = 32'b0;
    endcase
  end

endmodule
