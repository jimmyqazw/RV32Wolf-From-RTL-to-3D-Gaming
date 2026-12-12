// tb_lsu.sv — self-checking unit test for lsu.sv
//
// The reference model works on a byte array (mem[0..3]) instead of
// shifting 32-bit words, so it does not share the RTL's approach.
// Every legal load/store funct3 x every address offset is tested with
// random data; misaligned cases only check the `misaligned` flag
// (their be/wdata/load_data are never used by the CPU).
module tb_lsu;

  localparam int NUM_RANDOM = 100_000;

  logic [31:0] addr, store_data, rdata;
  logic [2:0]  funct3;
  logic [31:0] word_addr, wdata, load_data;
  logic [3:0]  be;
  logic        misaligned;

  lsu dut (.*);

  int errors = 0;
  int checks = 0;

  task automatic fail(string what, logic [31:0] got, logic [31:0] exp);
    errors++;
    if (errors <= 20)
      $display("MISMATCH %s funct3=%03b addr=%08h sd=%08h rdata=%08h got=%08h exp=%08h",
               what, funct3, addr, store_data, rdata, got, exp);
  endtask

  task automatic check(logic [31:0] a, logic [2:0] f, logic [31:0] sd, logic [31:0] rd);
    int          size;
    int          off;
    logic        exp_mis;
    logic [3:0]  exp_be;
    logic [31:0] exp_w, exp_l;
    logic [7:0]  mem [4];

    addr = a; funct3 = f; store_data = sd; rdata = rd;
    #1;
    checks++;

    size = (f[1:0] == 2'b00) ? 1 : (f[1:0] == 2'b01) ? 2 : 4;
    off  = int'(a[1:0]);
    exp_mis = (off % size) != 0;

    if (word_addr !== {a[31:2], 2'b00}) fail("word_addr", word_addr, {a[31:2], 2'b00});
    if (misaligned !== exp_mis)         fail("misaligned", 32'(misaligned), 32'(exp_mis));
    if (exp_mis) return;

    // store: which bytes, and what goes in each byte lane
    exp_be = 4'b0;
    exp_w  = 32'b0;
    for (int i = 0; i < size; i++) begin
      exp_be[off + i]           = 1'b1;
      exp_w[8*(off + i) +: 8]   = sd[8*i +: 8];
    end
    if (be    !== exp_be) fail("be", 32'(be), 32'(exp_be));
    if (wdata !== exp_w)  fail("wdata", wdata, exp_w);

    // load: read bytes off..off+size-1 from a byte array, then extend
    for (int i = 0; i < 4; i++) mem[i] = rd[8*i +: 8];
    exp_l = 32'b0;
    for (int i = 0; i < size; i++) exp_l[8*i +: 8] = mem[off + i];
    if (!f[2] && size < 4 && exp_l[8*size - 1])        // signed and negative
      for (int i = size; i < 4; i++) exp_l[8*i +: 8] = 8'hFF;
    if (load_data !== exp_l) fail("load_data", load_data, exp_l);
  endtask

  // legal funct3 values: LB/SB 000, LH/SH 001, LW/SW 010, LBU 100, LHU 101
  logic [2:0] f3s [] = '{3'b000, 3'b001, 3'b010, 3'b100, 3'b101};

  initial begin
    // every funct3 x offset with values that stress sign extension
    foreach (f3s[k])
      for (int o = 0; o < 4; o++) begin
        check(32'h0010_0000 + 32'(o), f3s[k], 32'h8899_AABB, 32'h8899_AABB);
        check(32'h0010_0000 + 32'(o), f3s[k], 32'h7F7F_7F7F, 32'h7F7F_7F7F);
        check(32'h1004_0000 + 32'(o), f3s[k], 32'hFFFF_FFFF, 32'h8080_8080);
      end

    for (int n = 0; n < NUM_RANDOM; n++)
      check($urandom, f3s[$urandom_range(4, 0)], $urandom, $urandom);

    if (errors != 0)
      $fatal(1, "tb_lsu: FAIL (%0d errors in %0d checks)", errors, checks);
    $display("tb_lsu: PASS (%0d checks)", checks);
    $finish;
  end

endmodule
