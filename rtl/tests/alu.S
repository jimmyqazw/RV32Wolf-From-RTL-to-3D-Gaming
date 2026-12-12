# alu.S — every R-type and I-type ALU instruction, LUI, AUIPC, writes to x0
# EXPECT: EXIT 0
# EXPECT_LAST: {pass_sw} {inst:pass_sw} {pass_sw} 0 00000000 10040004 00000000 15 HALT
#include "common.h"

TEST_START
  li a0, 0x12345678
  li a1, 0x0000ffff
  li a3, -8                 # 0xfffffff8
  li a4, 3
  li a5, 35                 # shift amount 35 -> only low 5 bits (3) used

  # --- R-type ---
  add  a2, a0, a1;  CHECK(1,  a2, 0x12355677)
  sub  a2, a0, a1;  CHECK(2,  a2, 0x12335679)
  and  a2, a0, a1;  CHECK(3,  a2, 0x00005678)
  or   a2, a0, a1;  CHECK(4,  a2, 0x1234ffff)
  xor  a2, a0, a1;  CHECK(5,  a2, 0x1234a987)
  sll  a2, a3, a4;  CHECK(6,  a2, 0xffffffc0)
  srl  a2, a3, a4;  CHECK(7,  a2, 0x1fffffff)
  sra  a2, a3, a4;  CHECK(8,  a2, 0xffffffff)
  sll  a2, a3, a5;  CHECK(9,  a2, 0xffffffc0)
  slt  a2, a3, a4;  CHECK(10, a2, 1)          # -8 < 3 signed
  sltu a2, a3, a4;  CHECK(11, a2, 0)          # 0xfffffff8 < 3 unsigned? no
  slt  a2, a4, a3;  CHECK(12, a2, 0)
  sltu a2, a4, a3;  CHECK(13, a2, 1)
  sub  a2, x0, a4;  CHECK(14, a2, -3)

  # --- I-type ---
  addi  a2, a0, -1;     CHECK(20, a2, 0x12345677)
  addi  a2, x0, 2047;   CHECK(21, a2, 2047)
  addi  a2, x0, -2048;  CHECK(22, a2, -2048)
  xori  a2, a1, -1;     CHECK(23, a2, 0xffff0000)
  ori   a2, x0, 0x7ff;  CHECK(24, a2, 0x7ff)
  andi  a2, a0, 0xff;   CHECK(25, a2, 0x78)
  andi  a2, a0, -16;    CHECK(26, a2, 0x12345670)
  slti  a2, a3, -7;     CHECK(27, a2, 1)
  slti  a2, a3, -8;     CHECK(28, a2, 0)
  sltiu a2, a4, -1;     CHECK(29, a2, 1)      # 3 < 0xffffffff
  sltiu a2, a3, 5;      CHECK(30, a2, 0)
  slli  a2, a1, 16;     CHECK(31, a2, 0xffff0000)
  srli  a2, a3, 28;     CHECK(32, a2, 0xf)
  srai  a2, a3, 1;      CHECK(33, a2, 0xfffffffc)
  srai  a2, a0, 31;     CHECK(34, a2, 0)

  # --- LUI / AUIPC ---
  lui   a2, 0xabcde;    CHECK(40, a2, 0xabcde000)
  lui   a2, 0xfffff;    CHECK(41, a2, 0xfffff000)
here:
  auipc a2, 0
  li gp, 42; LA_ABS(t6, here); bne a2, t6, fail
here2:
  auipc a2, 1
  li gp, 43; LA_ABS(t6, here2); li t5, 0x1000; add t6, t6, t5; bne a2, t6, fail

  # --- x0 stays 0 ---
  addi x0, x0, 5;       CHECK(50, x0, 0)
  lui  x0, 0x12345;     CHECK(51, x0, 0)
  add  a2, x0, x0;      CHECK(52, a2, 0)
  nop

  j pass
PASS_FAIL
