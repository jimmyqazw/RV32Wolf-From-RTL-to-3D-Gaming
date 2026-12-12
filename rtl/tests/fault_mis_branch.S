# fault_mis_branch.S — a branch to pc+6: no fault while NOT taken,
#                      cause 1 on the branch itself when taken
# EXPECT: FAULT 1 at {bad}
# EXPECT_LAST: {bad} 00000363 {bad} 0 00000000 00000000 00000000 0 FAULT:1
#include "common.h"

TEST_START
  .word 0x00001363          # bne x0, x0, .+6   (not taken -> fine)
  nop
bad:
  .word 0x00000363          # beq x0, x0, .+6   (taken -> misaligned target)
  j fail
  j fail
PASS_FAIL
