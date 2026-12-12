# branch_jump.S — all six branches taken / not taken, JAL, JALR, loops
# EXPECT: EXIT 0
# JALR to an odd address: next_pc has bit 0 cleared, ra = pc + 4
# EXPECT_TRACE: {jalr_odd} {inst:jalr_odd} {jalr_target} 1 {after_jalr} 00000000 00000000 0 OK
#include "common.h"

TEST_START
  li a0, -1
  li a1, 1
  li a2, 1

  # --- taken ---
  li gp, 1;  beq  a1, a2, 1f;  j fail; 1:
  li gp, 2;  bne  a0, a1, 1f;  j fail; 1:
  li gp, 3;  blt  a0, a1, 1f;  j fail; 1:     # -1 < 1 signed
  li gp, 4;  bge  a1, a0, 1f;  j fail; 1:
  li gp, 5;  bge  a1, a2, 1f;  j fail; 1:     # equal -> taken
  li gp, 6;  bltu a1, a0, 1f;  j fail; 1:     # 1 < 0xffffffff unsigned
  li gp, 7;  bgeu a0, a1, 1f;  j fail; 1:
  li gp, 8;  bgeu a1, a2, 1f;  j fail; 1:     # equal -> taken

  # --- not taken ---
  li gp, 10; beq  a0, a1, fail
  li gp, 11; bne  a1, a2, fail
  li gp, 12; blt  a1, a0, fail
  li gp, 13; blt  a1, a2, fail                 # equal -> not taken
  li gp, 14; bge  a0, a1, fail
  li gp, 15; bltu a0, a1, fail
  li gp, 16; bltu a1, a2, fail
  li gp, 17; bgeu a1, a0, fail

  # --- backward branch: sum 1..10 ---
  li gp, 20
  li t0, 10
  li t1, 0
loop:
  add  t1, t1, t0
  addi t0, t0, -1
  bnez t0, loop
  CHECK(21, t1, 55)

  # --- JAL writes pc+4 ---
  li gp, 30
  jal ra, jal_target
after_jal:
  j fail
jal_target:
  LA_ABS(t6, after_jal)
  li gp, 31; bne ra, t6, fail

  # --- JAL with rd = x0 ---
  li gp, 32
  jal x0, 1f
  j fail
1:

  # --- JALR clears bit 0 and writes pc+4 ---
  li gp, 40
  LA_ABS(t0, jalr_target)
  addi t0, t0, 1                 # odd address: bit 0 must be ignored
jalr_odd:
  jalr ra, 0(t0)
after_jalr:
  j fail
jalr_target:
  auipc t5, 0                    # PC itself must be even, not target+1
  LA_ABS(t6, jalr_target)
  li gp, 45; bne t5, t6, fail
  LA_ABS(t6, after_jalr)
  li gp, 41; bne ra, t6, fail

  # --- JALR with negative offset ---
  li gp, 42
  LA_ABS(t0, jalr_neg_target)
  addi t0, t0, 8
  jalr ra, -8(t0)
  j fail
jalr_neg_target:

  # --- JALR with rd == rs1: target uses the OLD rs1 ---
  li gp, 43
  LA_ABS(t0, same_target)
  jalr t0, 0(t0)
after_same:
  j fail
same_target:
  LA_ABS(t6, after_same)
  li gp, 44; bne t0, t6, fail

  # --- call / return ---
  li gp, 50
  li a0, 20
  call double_it
  CHECK(51, a0, 40)

  j pass

double_it:
  add a0, a0, a0
  ret

PASS_FAIL
