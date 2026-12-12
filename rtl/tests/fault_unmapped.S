# fault_unmapped.S — load from an unmapped address (just past RAM) is cause 4
# EXPECT: FAULT 4 at {bad}
# EXPECT_LAST: {bad} {inst:bad} {bad} 0 00000000 00000000 00000000 0 FAULT:4
#include "common.h"

TEST_START
  li t0, 0x01000000
bad:
  lw a0, 0(t0)
  j fail
PASS_FAIL
