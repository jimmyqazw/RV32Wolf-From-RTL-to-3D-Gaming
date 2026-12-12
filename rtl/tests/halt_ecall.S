# halt_ecall.S — ECALL halts; the HALT line has next_pc = pc and no write-back
# EXPECT: HALT ECALL
# EXPECT_LAST: {bad} 00000073 {bad} 0 00000000 00000000 00000000 0 HALT
#include "common.h"

TEST_START
  li a0, 1
bad:
  ecall
  li a0, 2                  # must never run
  j fail
PASS_FAIL
