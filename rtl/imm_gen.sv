// imm_gen.sv — RV32I immediate generator (purely combinational)
//
// Extracts and sign-extends the immediate for the I/S/B/U/J formats.
// The format is chosen by the control unit through `sel`.
// The sign bit is always inst[31].
module imm_gen (
  input  logic [31:0]         inst,
  input  rv32_pkg::imm_type_e sel,
  output logic [31:0]         imm
);
  import rv32_pkg::*;

  always_comb begin
    case (sel)
      IMM_I:   imm = {{20{inst[31]}}, inst[31:20]};
      IMM_S:   imm = {{20{inst[31]}}, inst[31:25], inst[11:7]};
      IMM_B:   imm = {{20{inst[31]}}, inst[7], inst[30:25], inst[11:8], 1'b0};
      IMM_U:   imm = {inst[31:12], 12'b0};
      IMM_J:   imm = {{12{inst[31]}}, inst[19:12], inst[20], inst[30:21], 1'b0};
      default: imm = 32'b0;
    endcase
  end

  // inst[6:0] (opcode) is never part of an immediate
  /* verilator lint_off UNUSEDSIGNAL */
  logic unused;
  assign unused = &{1'b0, inst[6:0]};
  /* verilator lint_on UNUSEDSIGNAL */

endmodule
