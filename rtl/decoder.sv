// decoder.sv — RV32I instruction decoder / control unit (purely combinational)
//
// Implements the legal-encoding table of docs/spec.md 8.3 exactly:
// anything not listed there is an illegal instruction (fault cause 0),
// including FENCE.I, every CSR instruction, MRET/WFI, 0x00000000 and
// 0xFFFFFFFF. FENCE decodes to a NOP; ECALL/EBREAK assert sys_halt.
//
// For an illegal instruction the output is {illegal=1, all other fields 0}.
module decoder (
  input  logic [31:0]     inst,
  output rv32_pkg::ctrl_t ctrl
);
  import rv32_pkg::*;

  logic [6:0] opcode;
  logic [2:0] funct3;
  logic [6:0] funct7;

  assign opcode = inst[6:0];
  assign funct3 = inst[14:12];
  assign funct7 = inst[31:25];

  logic  illegal;
  ctrl_t c;

  always_comb begin
    c       = '0;
    illegal = 1'b0;

    case (opcode)
      OPC_LUI: begin
        c.reg_we = 1'b1; c.a_sel = A_ZERO; c.b_sel = B_IMM; c.imm_type = IMM_U;
        c.alu_op = ALU_ADD; c.wb_sel = WB_ALU;
      end

      OPC_AUIPC: begin
        c.reg_we = 1'b1; c.a_sel = A_PC; c.b_sel = B_IMM; c.imm_type = IMM_U;
        c.alu_op = ALU_ADD; c.wb_sel = WB_ALU;
      end

      OPC_JAL: begin
        c.reg_we = 1'b1; c.jal = 1'b1; c.a_sel = A_PC; c.b_sel = B_IMM;
        c.imm_type = IMM_J; c.alu_op = ALU_ADD; c.wb_sel = WB_PC4;
      end

      OPC_JALR: begin
        if (funct3 == 3'b000) begin
          c.reg_we = 1'b1; c.jalr = 1'b1; c.a_sel = A_RS1; c.b_sel = B_IMM;
          c.imm_type = IMM_I; c.alu_op = ALU_ADD; c.wb_sel = WB_PC4;
        end else illegal = 1'b1;
      end

      OPC_BRANCH: begin
        // BEQ 000, BNE 001, BLT 100, BGE 101, BLTU 110, BGEU 111
        if (funct3 != 3'b010 && funct3 != 3'b011) begin
          c.branch = 1'b1; c.a_sel = A_PC; c.b_sel = B_IMM; c.imm_type = IMM_B;
          c.alu_op = ALU_ADD;
        end else illegal = 1'b1;
      end

      OPC_LOAD: begin
        // LB 000, LH 001, LW 010, LBU 100, LHU 101
        if (funct3 inside {3'b000, 3'b001, 3'b010, 3'b100, 3'b101}) begin
          c.reg_we = 1'b1; c.mem_read = 1'b1; c.a_sel = A_RS1; c.b_sel = B_IMM;
          c.imm_type = IMM_I; c.alu_op = ALU_ADD; c.wb_sel = WB_MEM;
        end else illegal = 1'b1;
      end

      OPC_STORE: begin
        // SB 000, SH 001, SW 010
        if (funct3 inside {3'b000, 3'b001, 3'b010}) begin
          c.mem_write = 1'b1; c.a_sel = A_RS1; c.b_sel = B_IMM; c.imm_type = IMM_S;
          c.alu_op = ALU_ADD;
        end else illegal = 1'b1;
      end

      OPC_OP_IMM: begin
        c.reg_we = 1'b1; c.a_sel = A_RS1; c.b_sel = B_IMM; c.imm_type = IMM_I;
        c.wb_sel = WB_ALU;
        case (funct3)
          3'b000: c.alu_op = ALU_ADD;    // ADDI
          3'b010: c.alu_op = ALU_SLT;    // SLTI
          3'b011: c.alu_op = ALU_SLTU;   // SLTIU
          3'b100: c.alu_op = ALU_XOR;    // XORI
          3'b110: c.alu_op = ALU_OR;     // ORI
          3'b111: c.alu_op = ALU_AND;    // ANDI
          3'b001: begin                  // SLLI
            if (funct7 == 7'b0000000) c.alu_op = ALU_SLL;
            else illegal = 1'b1;
          end
          3'b101: begin                  // SRLI / SRAI
            if      (funct7 == 7'b0000000) c.alu_op = ALU_SRL;
            else if (funct7 == 7'b0100000) c.alu_op = ALU_SRA;
            else illegal = 1'b1;
          end
          default: illegal = 1'b1;
        endcase
      end

      OPC_OP: begin
        c.reg_we = 1'b1; c.a_sel = A_RS1; c.b_sel = B_RS2; c.wb_sel = WB_ALU;
        if (funct7 == 7'b0000000) begin
          case (funct3)
            3'b000:  c.alu_op = ALU_ADD;
            3'b001:  c.alu_op = ALU_SLL;
            3'b010:  c.alu_op = ALU_SLT;
            3'b011:  c.alu_op = ALU_SLTU;
            3'b100:  c.alu_op = ALU_XOR;
            3'b101:  c.alu_op = ALU_SRL;
            3'b110:  c.alu_op = ALU_OR;
            default: c.alu_op = ALU_AND;   // 3'b111
          endcase
        end else if (funct7 == 7'b0100000 && funct3 == 3'b000) begin
          c.alu_op = ALU_SUB;
        end else if (funct7 == 7'b0100000 && funct3 == 3'b101) begin
          c.alu_op = ALU_SRA;
        end else illegal = 1'b1;
      end

      OPC_MISC_MEM: begin
        // FENCE = NOP; FENCE.I (001) and everything else are illegal
        if (funct3 != 3'b000) illegal = 1'b1;
      end

      OPC_SYSTEM: begin
        if (inst == INST_ECALL || inst == INST_EBREAK) c.sys_halt = 1'b1;
        else illegal = 1'b1;
      end

      default: illegal = 1'b1;
    endcase

    if (illegal) begin
      ctrl         = '0;
      ctrl.illegal = 1'b1;
    end else begin
      ctrl = c;
    end
  end

endmodule
