// tb_regfile.sv — self-checking unit test for regfile.sv
//
// A behavioral model (array) runs alongside the DUT. Every cycle:
//   - random read addresses, write enable, rd and data are driven at negedge
//   - both read ports are checked against the model BEFORE the posedge
//     (so a same-cycle read of rd must still return the old value)
//   - the model is updated at the posedge
// Also checks:
//   - x0 reads 0 even after writes to x0
//   - reset value: all registers read 0
//   - reset is asynchronous: asserted mid-cycle, it clears registers
//     without waiting for a clock edge
module tb_regfile;

  localparam int NUM_CYCLES = 50_000;

  logic        clk = 1'b0;
  logic        rst_n = 1'b0;
  logic [4:0]  rs1_addr, rs2_addr, rd_addr;
  logic [31:0] rs1_data, rs2_data, rd_data;
  logic        we;

  regfile dut (.*);

  /* verilator lint_off BLKSEQ */
  always #5 clk = ~clk;   // 10 ns clock
  /* verilator lint_on BLKSEQ */

  logic [31:0] model [32];
  int errors = 0;
  int checks = 0;

  task automatic report(string tag, logic [4:0] addr, logic [31:0] got, logic [31:0] exp);
    errors++;
    if (errors <= 20)
      $display("MISMATCH %s t=%0t x%0d got=%08h exp=%08h", tag, $time, addr, got, exp);
  endtask

  task automatic check_reads(string tag);
    checks++;
    if (rs1_data !== model[rs1_addr]) report({tag, " rs1"}, rs1_addr, rs1_data, model[rs1_addr]);
    if (rs2_data !== model[rs2_addr]) report({tag, " rs2"}, rs2_addr, rs2_data, model[rs2_addr]);
  endtask

  // Read every register through both ports (no clock edge needed)
  task automatic check_all(string tag);
    for (int i = 0; i < 32; i++) begin
      rs1_addr = 5'(i);
      rs2_addr = 5'(31 - i);
      #0.1;
      check_reads(tag);
    end
  endtask

  task automatic clear_model();
    for (int i = 0; i < 32; i++) model[i] = 32'b0;
  endtask

  task automatic random_cycles(int n);
    for (int c = 0; c < n; c++) begin
      @(negedge clk);
      we       = ($urandom_range(3, 0) != 0);              // 75% write
      rd_addr  = ($urandom_range(7, 0) == 0) ? 5'd0 : 5'($urandom); // extra x0 writes
      rd_data  = $urandom;
      rs1_addr = ($urandom_range(3, 0) == 0) ? rd_addr : 5'($urandom); // read-during-write
      rs2_addr = ($urandom_range(3, 0) == 0) ? rd_addr : 5'($urandom);
      #1;
      check_reads("cycle");
      @(posedge clk);
      if (we && rd_addr != 5'd0) model[rd_addr] = rd_data;
    end
  endtask

  initial begin
    we = 1'b0; rd_addr = '0; rd_data = '0; rs1_addr = '0; rs2_addr = '0;
    clear_model();

    // 1. reset value
    #2;
    check_all("in-reset");
    #11 rst_n = 1'b1;                 // release between clock edges
    check_all("after-reset");

    // 2. random traffic
    random_cycles(NUM_CYCLES);

    // 3. asynchronous reset in the middle of a cycle
    @(negedge clk);
    we = 1'b0;
    #2 rst_n = 1'b0;                  // no clock edge between here and the check
    clear_model();
    #0.5;
    check_all("async-reset");
    #10 rst_n = 1'b1;

    // 4. registers work again after reset
    random_cycles(NUM_CYCLES / 10);

    if (errors != 0)
      $fatal(1, "tb_regfile: FAIL (%0d errors in %0d checks)", errors, checks);
    $display("tb_regfile: PASS (%0d checks)", checks);
    $finish;
  end

endmodule
