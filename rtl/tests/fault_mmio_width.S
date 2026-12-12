# fault_mmio_width.S — SB to the Debug Output register is cause 4 (MMIO is LW/SW only)
#                      and prints nothing
# EXPECT: FAULT 4 at {bad}
# EXPECT_LAST: {bad} {inst:bad} {bad} 0 00000000 00000000 00000000 0 FAULT:4
#include "common.h"

TEST_START
  li t0, DEBUG_ADDR
  li a0, 'X'
bad:
  sb a0, 0(t0)
  j fail
PASS_FAIL
