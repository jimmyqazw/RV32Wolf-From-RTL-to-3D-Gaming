// branch_unit.sv — RV32I branch condition (purely combinational)
//
// funct3: BEQ 000, BNE 001, BLT 100, BGE 101, BLTU 110, BGEU 111.
// BLT/BGE are signed, BLTU/BGEU unsigned. 010/011 are not branches
// (the decoder flags them illegal) and give taken = 0.
// The top level must also AND `taken` with ctrl.branch.
module branch_unit (
  input  logic [31:0] rs1,
  input  logic [31:0] rs2,
  input  logic [2:0]  funct3,
  output logic        taken
);

  always_comb begin
    case (funct3)
      3'b000:  taken = (rs1 == rs2);
      3'b001:  taken = (rs1 != rs2);
      3'b100:  taken = ($signed(rs1) <  $signed(rs2));
      3'b101:  taken = ($signed(rs1) >= $signed(rs2));
      3'b110:  taken = (rs1 <  rs2);
      3'b111:  taken = (rs1 >= rs2);
      default: taken = 1'b0;
    endcase
  end

endmodule
