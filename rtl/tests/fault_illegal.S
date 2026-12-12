# fault_illegal.S — a CSR instruction is illegal (cause 0); nothing after it runs
# EXPECT: FAULT 0 at {bad}
# EXPECT_LAST: {bad} f1402573 {bad} 0 00000000 00000000 00000000 0 FAULT:0
#include "common.h"

TEST_START
  nop
bad:
  .word 0xf1402573          # csrr a0, mhartid
  j fail
PASS_FAIL
