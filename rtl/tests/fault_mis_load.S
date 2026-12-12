# fault_mis_load.S — aligned LH works; LW at address 2 mod 4 is cause 2
#                    (rd keeps its old value, nothing reaches the bus)
# EXPECT: FAULT 2 at {bad}
# EXPECT_LAST: {bad} {inst:bad} {bad} 0 00000000 00000000 00000000 0 FAULT:2
#include "common.h"

TEST_START
  li t0, 0x00100000
  lh a0, 2(t0)              # aligned half: OK
bad:
  lw a0, 2(t0)
  j fail
PASS_FAIL
