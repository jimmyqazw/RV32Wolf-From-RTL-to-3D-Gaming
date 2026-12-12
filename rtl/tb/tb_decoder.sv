// tb_decoder.sv — self-checking unit test for decoder.sv
//
// Reference model: a MASK/MATCH table, the same format the official
// riscv-opcodes project uses (inst & mask == match). It is written
// independently of the RTL's case statements. Each entry also says what
// control signals that instruction must produce.
//
// An instruction word that matches no entry must decode as illegal with
// every other control field 0.
//
// Stimulus:
//   1. Hand-picked words (NOP, FENCE, CSR ops, MRET, WFI, FENCE.I, 0, ~0 ...)
//   2. Every entry with random don't-care bits            (legal)
//   3. Every entry with one random bit inside its mask flipped (near misses)
//   4. Sweep opcode x funct3 x interesting funct7, random other bits
//   5. Fully random 32-bit words
module tb_decoder;
  import rv32_pkg::*;

  localparam int PER_ENTRY  = 2_000;
  localparam int NUM_RANDOM = 200_000;

  logic [31:0] inst;
  ctrl_t       ctrl;

  decoder dut (.inst(inst), .ctrl(ctrl));

  typedef struct {
    logic [31:0] mask;
    logic [31:0] match;
    string       name;
    ctrl_t       exp;
  } entry_t;

  entry_t tbl[$];
  int errors = 0;
  int checks = 0;
  int legal_seen = 0;
  int illegal_seen = 0;

  // ---- table construction ---------------------------------------------------
  function automatic ctrl_t mk(logic we, alu_op_e op, alu_a_sel_e a, alu_b_sel_e b,
                               imm_type_e imm, wb_sel_e wb,
                               logic rd, logic wr, logic br, logic jal, logic jalr,
                               logic halt);
    ctrl_t c;
    c = '0;
    c.reg_we = we; c.alu_op = op; c.a_sel = a; c.b_sel = b; c.imm_type = imm;
    c.wb_sel = wb; c.mem_read = rd; c.mem_write = wr; c.branch = br;
    c.jal = jal; c.jalr = jalr; c.sys_halt = halt;
    return c;
  endfunction

  task automatic add(logic [31:0] mask, logic [31:0] match, string name, ctrl_t exp);
    entry_t e;
    e.mask = mask; e.match = match; e.name = name; e.exp = exp;
    tbl.push_back(e);
  endtask

  localparam logic [31:0] M_OPC = 32'h0000_007f;   // opcode only
  localparam logic [31:0] M_F3  = 32'h0000_707f;   // opcode + funct3
  localparam logic [31:0] M_F7  = 32'hfe00_707f;   // opcode + funct3 + funct7
  localparam logic [31:0] M_ALL = 32'hffff_ffff;

  task automatic build_table();
    //                      we  op        a       b      imm    wb      rd wr br jal jalr halt
    add(M_OPC, 32'h0000_0037, "lui",   mk(1, ALU_ADD,  A_ZERO, B_IMM, IMM_U, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_OPC, 32'h0000_0017, "auipc", mk(1, ALU_ADD,  A_PC,   B_IMM, IMM_U, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_OPC, 32'h0000_006f, "jal",   mk(1, ALU_ADD,  A_PC,   B_IMM, IMM_J, WB_PC4, 0, 0, 0, 1, 0, 0));
    add(M_F3,  32'h0000_0067, "jalr",  mk(1, ALU_ADD,  A_RS1,  B_IMM, IMM_I, WB_PC4, 0, 0, 0, 0, 1, 0));

    add(M_F3,  32'h0000_0063, "beq",   mk(0, ALU_ADD,  A_PC,   B_IMM, IMM_B, WB_ALU, 0, 0, 1, 0, 0, 0));
    add(M_F3,  32'h0000_1063, "bne",   mk(0, ALU_ADD,  A_PC,   B_IMM, IMM_B, WB_ALU, 0, 0, 1, 0, 0, 0));
    add(M_F3,  32'h0000_4063, "blt",   mk(0, ALU_ADD,  A_PC,   B_IMM, IMM_B, WB_ALU, 0, 0, 1, 0, 0, 0));
    add(M_F3,  32'h0000_5063, "bge",   mk(0, ALU_ADD,  A_PC,   B_IMM, IMM_B, WB_ALU, 0, 0, 1, 0, 0, 0));
    add(M_F3,  32'h0000_6063, "bltu",  mk(0, ALU_ADD,  A_PC,   B_IMM, IMM_B, WB_ALU, 0, 0, 1, 0, 0, 0));
    add(M_F3,  32'h0000_7063, "bgeu",  mk(0, ALU_ADD,  A_PC,   B_IMM, IMM_B, WB_ALU, 0, 0, 1, 0, 0, 0));

    add(M_F3,  32'h0000_0003, "lb",    mk(1, ALU_ADD,  A_RS1,  B_IMM, IMM_I, WB_MEM, 1, 0, 0, 0, 0, 0));
    add(M_F3,  32'h0000_1003, "lh",    mk(1, ALU_ADD,  A_RS1,  B_IMM, IMM_I, WB_MEM, 1, 0, 0, 0, 0, 0));
    add(M_F3,  32'h0000_2003, "lw",    mk(1, ALU_ADD,  A_RS1,  B_IMM, IMM_I, WB_MEM, 1, 0, 0, 0, 0, 0));
    add(M_F3,  32'h0000_4003, "lbu",   mk(1, ALU_ADD,  A_RS1,  B_IMM, IMM_I, WB_MEM, 1, 0, 0, 0, 0, 0));
    add(M_F3,  32'h0000_5003, "lhu",   mk(1, ALU_ADD,  A_RS1,  B_IMM, IMM_I, WB_MEM, 1, 0, 0, 0, 0, 0));

    add(M_F3,  32'h0000_0023, "sb",    mk(0, ALU_ADD,  A_RS1,  B_IMM, IMM_S, WB_ALU, 0, 1, 0, 0, 0, 0));
    add(M_F3,  32'h0000_1023, "sh",    mk(0, ALU_ADD,  A_RS1,  B_IMM, IMM_S, WB_ALU, 0, 1, 0, 0, 0, 0));
    add(M_F3,  32'h0000_2023, "sw",    mk(0, ALU_ADD,  A_RS1,  B_IMM, IMM_S, WB_ALU, 0, 1, 0, 0, 0, 0));

    add(M_F3,  32'h0000_0013, "addi",  mk(1, ALU_ADD,  A_RS1,  B_IMM, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F3,  32'h0000_2013, "slti",  mk(1, ALU_SLT,  A_RS1,  B_IMM, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F3,  32'h0000_3013, "sltiu", mk(1, ALU_SLTU, A_RS1,  B_IMM, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F3,  32'h0000_4013, "xori",  mk(1, ALU_XOR,  A_RS1,  B_IMM, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F3,  32'h0000_6013, "ori",   mk(1, ALU_OR,   A_RS1,  B_IMM, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F3,  32'h0000_7013, "andi",  mk(1, ALU_AND,  A_RS1,  B_IMM, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h0000_1013, "slli",  mk(1, ALU_SLL,  A_RS1,  B_IMM, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h0000_5013, "srli",  mk(1, ALU_SRL,  A_RS1,  B_IMM, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h4000_5013, "srai",  mk(1, ALU_SRA,  A_RS1,  B_IMM, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));

    add(M_F7,  32'h0000_0033, "add",   mk(1, ALU_ADD,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h4000_0033, "sub",   mk(1, ALU_SUB,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h0000_1033, "sll",   mk(1, ALU_SLL,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h0000_2033, "slt",   mk(1, ALU_SLT,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h0000_3033, "sltu",  mk(1, ALU_SLTU, A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h0000_4033, "xor",   mk(1, ALU_XOR,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h0000_5033, "srl",   mk(1, ALU_SRL,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h4000_5033, "sra",   mk(1, ALU_SRA,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h0000_6033, "or",    mk(1, ALU_OR,   A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_F7,  32'h0000_7033, "and",   mk(1, ALU_AND,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));

    add(M_F3,  32'h0000_000f, "fence", mk(0, ALU_ADD,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 0));
    add(M_ALL, 32'h0000_0073, "ecall", mk(0, ALU_ADD,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 1));
    add(M_ALL, 32'h0010_0073, "ebreak",mk(0, ALU_ADD,  A_RS1,  B_RS2, IMM_I, WB_ALU, 0, 0, 0, 0, 0, 1));
  endtask

  // ---- reference lookup -----------------------------------------------------
  // Returns the matching entry index, or -1 if the word is illegal.
  function automatic int lookup(logic [31:0] w);
    int hit = -1;
    foreach (tbl[k]) begin
      if ((w & tbl[k].mask) == tbl[k].match) begin
        if (hit != -1) $fatal(1, "table error: %08h matches %s and %s", w, tbl[hit].name, tbl[k].name);
        hit = k;
      end
    end
    return hit;
  endfunction

  // Which fields matter for a given legal entry. Fields that the instruction
  // does not use are don't-care (e.g. imm_type of an R-type).
  task automatic compare(logic [31:0] w, int k);
    ctrl_t e;
    logic  bad;
    e   = tbl[k].exp;
    bad = 1'b0;
    if (ctrl.illegal   !== 1'b0)        bad = 1'b1;
    if (ctrl.reg_we    !== e.reg_we)    bad = 1'b1;
    if (ctrl.mem_read  !== e.mem_read)  bad = 1'b1;
    if (ctrl.mem_write !== e.mem_write) bad = 1'b1;
    if (ctrl.branch    !== e.branch)    bad = 1'b1;
    if (ctrl.jal       !== e.jal)       bad = 1'b1;
    if (ctrl.jalr      !== e.jalr)      bad = 1'b1;
    if (ctrl.sys_halt  !== e.sys_halt)  bad = 1'b1;
    if (tbl[k].name != "fence" && tbl[k].name != "ecall" && tbl[k].name != "ebreak") begin
      if (ctrl.alu_op !== e.alu_op) bad = 1'b1;
      if (ctrl.a_sel  !== e.a_sel)  bad = 1'b1;
      if (ctrl.b_sel  !== e.b_sel)  bad = 1'b1;
      if (e.b_sel == B_IMM && ctrl.imm_type !== e.imm_type) bad = 1'b1;
    end
    if (e.reg_we && ctrl.wb_sel !== e.wb_sel) bad = 1'b1;
    if (bad) begin
      errors++;
      if (errors <= 20)
        $display("MISMATCH %s inst=%08h got=%05h exp=%05h", tbl[k].name, w, ctrl, e);
    end
  endtask

  task automatic check(logic [31:0] w);
    int k;
    inst = w;
    #1;
    checks++;
    k = lookup(w);
    if (k < 0) begin
      ctrl_t exp_illegal;
      exp_illegal = '0;
      exp_illegal.illegal = 1'b1;
      illegal_seen++;
      if (ctrl !== exp_illegal) begin
        errors++;
        if (errors <= 20) $display("MISMATCH illegal inst=%08h got=%05h", w, ctrl);
      end
    end else begin
      legal_seen++;
      compare(w, k);
    end
  endtask

  // ---- stimulus -------------------------------------------------------------
  initial begin
    build_table();

    // 1. hand-picked
    check(32'h0000_0013);   // nop (addi x0,x0,0)
    check(32'h0ff0_000f);   // fence iorw,iorw
    check(32'h0000_100f);   // fence.i            -> illegal
    check(32'h3400_1073);   // csrrw x0,mscratch  -> illegal
    check(32'hf140_2573);   // csrr a0,mhartid    -> illegal
    check(32'h3020_0073);   // mret               -> illegal
    check(32'h1050_0073);   // wfi                -> illegal
    check(32'h0000_00f3);   // ecall with rd=1    -> illegal
    check(32'h0000_0073);   // ecall
    check(32'h0010_0073);   // ebreak
    check(32'h0000_0000);   // all zero           -> illegal
    check(32'hffff_ffff);   // all one            -> illegal
    check(32'h0200_00b3);   // mul x1,x0,x0 (M)   -> illegal
    check(32'h0201_5093);   // srli x1,x2,32 (shamt[5]=1) -> illegal
    check(32'h0000_4501);   // compressed (c.li)  -> illegal

    // 2. every entry with random don't-care bits, 3. one-bit near misses
    foreach (tbl[k]) begin
      for (int n = 0; n < PER_ENTRY; n++)
        check((($urandom) & ~tbl[k].mask) | tbl[k].match);
      for (int n = 0; n < PER_ENTRY; n++) begin
        logic [31:0] w;
        logic [4:0] b;
        w = (($urandom) & ~tbl[k].mask) | tbl[k].match;
        do b = 5'($urandom); while (tbl[k].mask[b] == 1'b0);
        w[b] = ~w[b];
        check(w);
      end
    end

    // 4. opcode x funct3 x funct7 sweep
    for (int op = 0; op < 128; op++)
      for (int f3 = 0; f3 < 8; f3++)
        for (int s = 0; s < 6; s++) begin
          logic [31:0] w;
          logic [6:0]  f7;
          case (s)
            0: f7 = 7'h00;  1: f7 = 7'h20;  2: f7 = 7'h01;
            3: f7 = 7'h7f;  4: f7 = 7'h40;  default: f7 = 7'($urandom);
          endcase
          for (int r = 0; r < 4; r++) begin
            w = $urandom;
            w[6:0] = 7'(op); w[14:12] = 3'(f3); w[31:25] = f7;
            check(w);
          end
        end

    // 5. fully random
    for (int n = 0; n < NUM_RANDOM; n++) check($urandom);

    if (errors != 0)
      $fatal(1, "tb_decoder: FAIL (%0d / %0d checks failed)", errors, checks);
    $display("tb_decoder: PASS (%0d checks: %0d legal, %0d illegal)",
             checks, legal_seen, illegal_seen);
    $finish;
  end

endmodule
