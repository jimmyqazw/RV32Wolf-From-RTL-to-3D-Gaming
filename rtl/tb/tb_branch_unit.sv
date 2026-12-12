// tb_branch_unit.sv — self-checking unit test for branch_unit.sv
//
// The reference does signed compares by hand (sign bits first, then an
// unsigned compare) instead of using $signed, so it does not share the
// RTL's approach. All 8 funct3 values are tested (010/011 must give 0).
module tb_branch_unit;

  localparam int NUM_RANDOM = 200_000;

  logic [31:0] rs1, rs2;
  logic [2:0]  funct3;
  logic        taken;

  branch_unit dut (.rs1(rs1), .rs2(rs2), .funct3(funct3), .taken(taken));

  int errors = 0;
  int checks = 0;

  function automatic logic ref_taken(logic [31:0] a, logic [31:0] b, logic [2:0] f);
    logic lt_s, lt_u;
    lt_u = (a < b);
    lt_s = (a[31] != b[31]) ? a[31] : lt_u;
    case (f)
      3'b000:  return a == b;
      3'b001:  return a != b;
      3'b100:  return lt_s;
      3'b101:  return !lt_s;
      3'b110:  return lt_u;
      3'b111:  return !lt_u;
      default: return 1'b0;
    endcase
  endfunction

  task automatic check(logic [31:0] a, logic [31:0] b, logic [2:0] f);
    logic exp;
    rs1 = a; rs2 = b; funct3 = f;
    #1;
    exp = ref_taken(a, b, f);
    checks++;
    if (taken !== exp) begin
      errors++;
      if (errors <= 20)
        $display("MISMATCH funct3=%03b rs1=%08h rs2=%08h got=%b exp=%b", f, a, b, taken, exp);
    end
  endtask

  logic [31:0] corners [] = '{
    32'h0000_0000, 32'h0000_0001, 32'h7FFF_FFFF, 32'h8000_0000,
    32'h8000_0001, 32'hFFFF_FFFF, 32'hFFFF_FFFE, 32'h1234_5678
  };

  initial begin
    foreach (corners[i])
      foreach (corners[j])
        for (int f = 0; f < 8; f++)
          check(corners[i], corners[j], 3'(f));

    for (int n = 0; n < NUM_RANDOM; n++) begin
      logic [31:0] a, b;
      a = $urandom;
      // 1/4 of the time make the operands equal so BEQ/BGE paths get hit
      b = ($urandom_range(3, 0) == 0) ? a : $urandom;
      check(a, b, 3'($urandom));
    end

    if (errors != 0)
      $fatal(1, "tb_branch_unit: FAIL (%0d / %0d checks failed)", errors, checks);
    $display("tb_branch_unit: PASS (%0d checks)", checks);
    $finish;
  end

endmodule
