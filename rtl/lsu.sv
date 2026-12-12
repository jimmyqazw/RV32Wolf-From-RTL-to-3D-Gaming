// lsu.sv — load/store unit (purely combinational)
//
// Given the effective address and funct3 of a load/store, produces the
// data-port signals of spec 12.2 and the load result:
//   word_addr  effective address with the low 2 bits cleared
//   be         byte enable (SB/LB: 1 bit, SH/LH: 2 bits, SW/LW: 4 bits)
//   wdata      store data moved onto its byte lane(s); other lanes are 0
//              (so it can also be used for tr_mem_wdata, spec 13.3)
//   misaligned half not 2-byte aligned, or word not 4-byte aligned
//   load_data  byte/half/word picked from the aligned word and sign- or
//              zero-extended (LB/LH signed, LBU/LHU unsigned)
//
// funct3[1:0]: 00 byte, 01 half, 10 word.  funct3[2]: 1 = unsigned load.
module lsu (
  input  logic [31:0] addr,
  input  logic [2:0]  funct3,
  input  logic [31:0] store_data,
  input  logic [31:0] rdata,        // whole aligned word from memory
  output logic [31:0] word_addr,
  output logic [3:0]  be,
  output logic [31:0] wdata,
  output logic        misaligned,
  output logic [31:0] load_data
);

  logic [1:0]  off;
  logic [4:0]  shamt;               // 8 * off
  logic [15:0] lane;                // loaded byte/half shifted down to bit 0
  logic [31:0] shifted;

  assign off       = addr[1:0];
  assign shamt     = {off, 3'b000};
  assign word_addr = {addr[31:2], 2'b00};
  assign shifted   = rdata >> shamt;

  /* verilator lint_off UNUSEDSIGNAL */
  logic [15:0] shifted_hi_unused;    // only the low 16 bits matter for LB/LH
  assign shifted_hi_unused = shifted[31:16];
  /* verilator lint_on UNUSEDSIGNAL */
  assign lane = shifted[15:0];

  always_comb begin
    case (funct3[1:0])
      2'b00: begin                                     // byte
        misaligned = 1'b0;
        be         = 4'b0001 << off;
        wdata      = {24'b0, store_data[7:0]} << shamt;
      end
      2'b01: begin                                     // half
        misaligned = off[0];
        be         = 4'b0011 << off;
        wdata      = {16'b0, store_data[15:0]} << shamt;
      end
      default: begin                                   // word
        misaligned = (off != 2'b00);
        be         = 4'b1111;
        wdata      = store_data;
      end
    endcase
  end

  always_comb begin
    case (funct3)
      3'b000:  load_data = {{24{lane[7]}},  lane[7:0]};   // LB
      3'b001:  load_data = {{16{lane[15]}}, lane[15:0]};  // LH
      3'b100:  load_data = {24'b0, lane[7:0]};            // LBU
      3'b101:  load_data = {16'b0, lane[15:0]};           // LHU
      default: load_data = rdata;                         // LW
    endcase
  end

endmodule
