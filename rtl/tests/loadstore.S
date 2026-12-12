# loadstore.S — LB/LH/LW/LBU/LHU, SB/SH/SW at every legal offset, sign extension
# EXPECT: EXIT 0
# Trace lines for a byte load, a byte store and a half store (spec 13.3:
# mem_addr word-aligned, mem_wdata on its byte lanes with other lanes 0):
# EXPECT_TRACE: {lb3} {inst:lb3} {lb3+4} 11 ffffff88 00000000 00000000 0 OK
# EXPECT_TRACE: {sb3} {inst:sb3} {sb3+4} 0 00000000 00100008 d3000000 8 OK
# EXPECT_TRACE: {sh2} {inst:sh2} {sh2+4} 0 00000000 0010000c 56780000 12 OK
#include "common.h"

TEST_START
  li s0, 0x00100000          # scratch area in RAM

  li a0, 0x8899aabb
  sw a0, 0(s0)
  lw  a1, 0(s0);  CHECK(1,  a1, 0x8899aabb)

  # bytes, signed and unsigned
  lb  a1, 0(s0);  CHECK(2,  a1, 0xffffffbb)
  lb  a1, 1(s0);  CHECK(3,  a1, 0xffffffaa)
  lb  a1, 2(s0);  CHECK(4,  a1, 0xffffff99)
lb3:
  lb  a1, 3(s0);  CHECK(5,  a1, 0xffffff88)
  lbu a1, 0(s0);  CHECK(6,  a1, 0xbb)
  lbu a1, 3(s0);  CHECK(7,  a1, 0x88)

  # halves
  lh  a1, 0(s0);  CHECK(10, a1, 0xffffaabb)
  lh  a1, 2(s0);  CHECK(11, a1, 0xffff8899)
  lhu a1, 0(s0);  CHECK(12, a1, 0xaabb)
  lhu a1, 2(s0);  CHECK(13, a1, 0x8899)

  # positive values are not sign-extended
  li a0, 0x7f6f5f4f
  sw a0, 4(s0)
  lb  a1, 4(s0);  CHECK(14, a1, 0x4f)
  lh  a1, 6(s0);  CHECK(15, a1, 0x7f6f)

  # SB to each byte lane leaves the other bytes alone
  li a0, 0x11223344
  sw a0, 8(s0)
  li a0, 0xa0;  sb a0, 8(s0);   lw a1, 8(s0); CHECK(20, a1, 0x112233a0)
  li a0, 0xb1;  sb a0, 9(s0);   lw a1, 8(s0); CHECK(21, a1, 0x1122b1a0)
  li a0, 0xc2;  sb a0, 10(s0);  lw a1, 8(s0); CHECK(22, a1, 0x11c2b1a0)
  li a0, 0xd3
sb3:
  sb a0, 11(s0);  lw a1, 8(s0); CHECK(23, a1, 0xd3c2b1a0)

  # SH to both halves; upper bits of the source register are dropped
  li a0, 0xffff1234; sh a0, 12(s0)
  li a0, 0xffff5678
sh2:
  sh a0, 14(s0)
  lw a1, 12(s0); CHECK(30, a1, 0x56781234)

  # negative offsets
  addi s1, s0, 32
  li a0, 0xcafef00d
  sw a0, -16(s1)
  lw a1, 16(s0); CHECK(40, a1, 0xcafef00d)
  lw a1, -16(s1); CHECK(41, a1, 0xcafef00d)

  # load into x0 is discarded
  lw x0, 0(s0); CHECK(50, x0, 0)

  # load-use: value from a load used right away
  lw a1, 0(s0)
  addi a1, a1, 1
  CHECK(51, a1, 0x8899aabc)

  # last word of RAM
  li s2, 0x00fffffc
  li a0, 0x0badbeef
  sw a0, 0(s2)
  lw a1, 0(s2); CHECK(60, a1, 0x0badbeef)

  j pass
PASS_FAIL
