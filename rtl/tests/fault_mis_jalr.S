# fault_mis_jalr.S — JALR to an address with bit 1 set: cause 1, reported on the
#                    JALR itself, and the link register is NOT written
# EXPECT: FAULT 1 at {bad}
# EXPECT_LAST: {bad} {inst:bad} {bad} 0 00000000 00000000 00000000 0 FAULT:1
#include "common.h"

TEST_START
  LA_ABS(t0, target)
  addi t0, t0, 2
bad:
  jalr ra, 0(t0)
  j fail
target:
  j fail
PASS_FAIL
