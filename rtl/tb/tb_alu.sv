// tb_alu.sv — self-checking unit test for alu.sv
//
// The reference model below is written differently from the RTL on purpose
// (no $signed / >>> ), so a mistake in one is unlikely to be repeated in the other.
//   1. Directed: every op x every pair of corner-case operands.
//   2. Random:   NUM_RANDOM random (a, b, op) triples.
// Exits with $fatal (non-zero) on any mismatch.
module tb_alu;
  import rv32_pkg::*;

  localparam int NUM_RANDOM = 200_000;

  logic [31:0] a, b, y;
  alu_op_e     op;

  alu dut (.a(a), .b(b), .op(op), .y(y));

  int errors = 0;
  int checks = 0;

  function automatic logic [31:0] ref_alu(logic [31:0] ra, logic [31:0] rb, alu_op_e rop);
    logic [4:0]  s;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [63:0] wide;  // only the low 32 bits are the result
    /* verilator lint_on UNUSEDSIGNAL */
    s = rb[4:0];
    case (rop)
      ALU_ADD:  return ra + rb;
      ALU_SUB:  return ra + ~rb + 32'd1;
      ALU_SLL:  begin wide = {32'b0, ra} << s; return wide[31:0]; end
      ALU_SLT:  return (ra[31] != rb[31]) ? {31'b0, ra[31]} : {31'b0, ra < rb};
      ALU_SLTU: return {31'b0, ra < rb};
      ALU_XOR:  return ra ^ rb;
      ALU_SRL:  return ra >> s;
      ALU_SRA:  begin
                  // sign-fill the top s bits by hand
                  wide = {{32{ra[31]}}, ra} >> s;
                  return wide[31:0];
                end
      ALU_OR:   return ra | rb;
      ALU_AND:  return ra & rb;
      default:  return 32'hDEAD_BEEF;
    endcase
  endfunction

  task automatic check(logic [31:0] ta, logic [31:0] tb_, alu_op_e top);
    logic [31:0] exp;
    a  = ta;
    b  = tb_;
    op = top;
    #1;
    exp = ref_alu(ta, tb_, top);
    checks++;
    if (y !== exp) begin
      errors++;
      if (errors <= 20)
        $display("MISMATCH op=%s a=%08h b=%08h got=%08h exp=%08h",
                 top.name(), ta, tb_, y, exp);
    end
  endtask

  // Corner-case operands. Values like 32'hFFFF_FFE1 check that only b[4:0]
  // is used as the shift amount.
  logic [31:0] corners [] = '{
    32'h0000_0000, 32'h0000_0001, 32'h0000_0002, 32'h0000_001F,
    32'h0000_0020, 32'h0000_0021, 32'h7FFF_FFFF, 32'h8000_0000,
    32'h8000_0001, 32'hFFFF_FFFF, 32'hFFFF_FFFE, 32'hFFFF_FFE1,
    32'h5555_5555, 32'hAAAA_AAAA, 32'h1234_5678, 32'hFFFF_F800
  };

  initial begin
    // 1. directed
    foreach (corners[i])
      foreach (corners[j])
        for (int o = 0; o < ALU_NUM_OPS; o++)
          check(corners[i], corners[j], alu_op_e'(o));

    // 2. random
    for (int n = 0; n < NUM_RANDOM; n++)
      check($urandom, $urandom, alu_op_e'($urandom_range(ALU_NUM_OPS - 1, 0)));

    if (errors != 0)
      $fatal(1, "tb_alu: FAIL (%0d / %0d checks failed)", errors, checks);
    $display("tb_alu: PASS (%0d checks)", checks);
    $finish;
  end

endmodule
