# mmio.S — Debug Output, write-only regs read 0, read-only regs ignore writes,
#          Timer formula, Framebuffer byte/half/word access, Display Control
# EXPECT: EXIT 0
# EXPECT_STDOUT: OK
#include "common.h"

TEST_START
  # Debug Output: "OK\n"
  li t0, DEBUG_ADDR
  li a0, 'O'; sw a0, 0(t0)
  li a0, 'K'; sw a0, 0(t0)
  li a0, 10;  sw a0, 0(t0)

  # write-only registers read 0
  lw a1, 0(t0);             CHECK(1, a1, 0)
  li t1, DISP_ADDR; lw a1, 0(t1); CHECK(2, a1, 0)
  li t1, EXIT_ADDR; lw a1, 0(t1); CHECK(3, a1, 0)   # reading Exit does not halt

  # Keyboard: idle = 0, writes ignored (no fault)
  li t1, KEY_ADDR
  li a0, 0x3f; sw a0, 0(t1)
  lw a1, 0(t1);             CHECK(4, a1, 0)

  # Timer: floor(instret / 10000); early in the program it is 0
  li t1, TIMER_ADDR
  lw a1, 0(t1);             CHECK(5, a1, 0)
  sw a0, 0(t1)                                      # write ignored
  # burn ~14000 instructions -> timer becomes 1
  li a2, 7000
1:
  addi a2, a2, -1
  bnez a2, 1b
  lw a1, 0(t1);             CHECK(6, a1, 1)

  # Framebuffer behaves like memory, byte/half/word
  li t1, FB_BASE
  li a0, 0x1234;  sh a0, 2(t1)
  li a0, 0x56;    sb a0, 1(t1)
  lw  a1, 0(t1);            CHECK(10, a1, 0x12345600)
  lhu a1, 2(t1);            CHECK(11, a1, 0x1234)
  lb  a1, 1(t1);            CHECK(12, a1, 0x56)
  # last word of the 64 KiB window (beyond the 38,400 visible bytes)
  li t1, 0x1000fffc
  li a0, 0xdeadbeef; sw a0, 0(t1)
  lw a1, 0(t1);             CHECK(13, a1, 0xdeadbeef)

  # Display Control
  li t1, DISP_ADDR
  li a0, 1; sw a0, 0(t1)

  j pass
PASS_FAIL
