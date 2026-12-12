// regfile.sv — RV32I integer register file (x0..x31)
//
// - Two combinational read ports, one write port (written on posedge clk).
// - x0 always reads 0; writes to x0 are ignored (spec 9.1).
// - Asynchronous active-low reset clears every register (spec 9.4).
// - Reading the register being written in the same cycle returns the OLD
//   value; the new value is visible after the posedge (single-cycle CPU).
module regfile (
  input  logic        clk,
  input  logic        rst_n,

  input  logic [4:0]  rs1_addr,
  input  logic [4:0]  rs2_addr,
  output logic [31:0] rs1_data,
  output logic [31:0] rs2_data,

  input  logic        we,
  input  logic [4:0]  rd_addr,
  input  logic [31:0] rd_data
);

  logic [31:0] regs [32];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < 32; i++) regs[i] <= 32'b0;
    end else if (we && (rd_addr != 5'd0)) begin
      regs[rd_addr] <= rd_data;
    end
  end

  assign rs1_data = (rs1_addr == 5'd0) ? 32'b0 : regs[rs1_addr];
  assign rs2_data = (rs2_addr == 5'd0) ? 32'b0 : regs[rs2_addr];

endmodule
