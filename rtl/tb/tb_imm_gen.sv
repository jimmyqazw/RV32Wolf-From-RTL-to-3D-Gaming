// tb_imm_gen.sv — self-checking unit test for imm_gen.sv
//
// The check goes in the opposite direction from the RTL: the testbench
// ENCODES a known immediate into an instruction (with random bits in every
// field that is not part of the immediate), then expects imm_gen to DECODE
// it back to the sign-extended original value.
//   1. Known real instructions assembled by hand.
//   2. Corner immediates (0, 1, min, max, -1, ...) for each format.
//   3. NUM_RANDOM random immediates per format.
module tb_imm_gen;
  import rv32_pkg::*;

  localparam int NUM_RANDOM = 100_000;

  logic [31:0] inst, imm;
  imm_type_e   sel;

  imm_gen dut (.inst(inst), .sel(sel), .imm(imm));

  int errors = 0;
  int checks = 0;

  // --- encoders: value -> instruction bits (other bits random) --------------
  function automatic logic [31:0] encode(imm_type_e t, logic [31:0] v, logic [31:0] noise);
    logic [31:0] i;
    i = noise;
    case (t)
      IMM_I: i[31:20] = v[11:0];
      IMM_S: begin i[31:25] = v[11:5]; i[11:7] = v[4:0]; end
      IMM_B: begin i[31] = v[12]; i[7] = v[11]; i[30:25] = v[10:5]; i[11:8] = v[4:1]; end
      IMM_U: i[31:12] = v[31:12];
      IMM_J: begin i[31] = v[20]; i[19:12] = v[19:12]; i[20] = v[11]; i[30:21] = v[10:1]; end
      default: ;
    endcase
    return i;
  endfunction

  // --- legalize a raw value to what each format can represent ---------------
  function automatic logic [31:0] legalize(imm_type_e t, logic [31:0] r);
    case (t)
      IMM_I, IMM_S: return 32'($signed(r[11:0]));            // 12-bit signed
      IMM_B:        return 32'($signed({r[12:1], 1'b0}));    // 13-bit signed, even
      IMM_U:        return {r[31:12], 12'b0};
      IMM_J:        return 32'($signed({r[20:1], 1'b0}));    // 21-bit signed, even
      default:      return 32'b0;
    endcase
  endfunction

  task automatic check_raw(logic [31:0] ti, imm_type_e t, logic [31:0] exp, string tag);
    inst = ti;
    sel  = t;
    #1;
    checks++;
    if (imm !== exp) begin
      errors++;
      if (errors <= 20)
        $display("MISMATCH %s sel=%s inst=%08h got=%08h exp=%08h",
                 tag, t.name(), ti, imm, exp);
    end
  endtask

  task automatic check_value(imm_type_e t, logic [31:0] raw, string tag);
    logic [31:0] v;
    v = legalize(t, raw);
    check_raw(encode(t, v, $urandom), t, v, tag);
  endtask

  logic [31:0] corners [] = '{
    32'h0000_0000, 32'h0000_0001, 32'h0000_0002, 32'h0000_0FFE,
    32'h0000_07FF, 32'h0000_0800, 32'h0000_0FFF, 32'h0000_1000,
    32'h0000_1FFE, 32'h000F_FFFE, 32'h0010_0000, 32'h001F_FFFE,
    32'h7FFF_F000, 32'h8000_0000, 32'hFFFF_F000, 32'hFFFF_FFFF,
    32'h5555_5555, 32'hAAAA_AAAA
  };

  initial begin
    // 1. hand-assembled instructions
    check_raw(32'hfff00093, IMM_I, 32'hffff_ffff, "addi x1,x0,-1");
    check_raw(32'h7ff00093, IMM_I, 32'h0000_07ff, "addi x1,x0,2047");
    check_raw(32'h80000093, IMM_I, 32'hffff_f800, "addi x1,x0,-2048");
    check_raw(32'hfe112e23, IMM_S, 32'hffff_fffc, "sw x1,-4(x2)");
    check_raw(32'h00112423, IMM_S, 32'h0000_0008, "sw x1,8(x2)");
    check_raw(32'hfe000ce3, IMM_B, 32'hffff_fff8, "beq x0,x0,-8");
    check_raw(32'h00000463, IMM_B, 32'h0000_0008, "beq x0,x0,8");
    check_raw(32'h123450b7, IMM_U, 32'h1234_5000, "lui x1,0x12345");
    check_raw(32'hfffff097, IMM_U, 32'hffff_f000, "auipc x1,0xfffff");
    check_raw(32'hffdff06f, IMM_J, 32'hffff_fffc, "jal x0,-4");
    check_raw(32'h008000ef, IMM_J, 32'h0000_0008, "jal x1,8");

    // 2. corner immediates, 3. random immediates
    for (int t = 0; t < IMM_NUM_TYPES; t++) begin
      foreach (corners[k]) check_value(imm_type_e'(t), corners[k], "corner");
      for (int n = 0; n < NUM_RANDOM; n++) check_value(imm_type_e'(t), $urandom, "random");
    end

    if (errors != 0)
      $fatal(1, "tb_imm_gen: FAIL (%0d / %0d checks failed)", errors, checks);
    $display("tb_imm_gen: PASS (%0d checks)", checks);
    $finish;
  end

endmodule
