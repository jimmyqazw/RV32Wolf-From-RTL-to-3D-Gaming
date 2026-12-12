# halt_ebreak.S — EBREAK halts
# EXPECT: HALT EBREAK
# EXPECT_LAST: {bad} 00100073 {bad} 0 00000000 00000000 00000000 0 HALT
#include "common.h"

TEST_START
  nop
bad:
  ebreak
  j fail
PASS_FAIL
