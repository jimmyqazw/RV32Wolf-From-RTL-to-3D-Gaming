# fault_mis_store.S — SH to an odd address is cause 3 and the store is not done
# EXPECT: FAULT 3 at {bad}
# EXPECT_LAST: {bad} {inst:bad} {bad} 0 00000000 00000000 00000000 0 FAULT:3
#include "common.h"

TEST_START
  li t0, 0x00100000
  li a0, 0x1234
bad:
  sh a0, 1(t0)
  j fail
PASS_FAIL
