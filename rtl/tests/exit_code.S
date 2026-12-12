# exit_code.S — a non-zero exit code is reported, and the Exit SW is traced
# EXPECT: EXIT 42
# EXPECT_LAST: {bad} {inst:bad} {bad} 0 00000000 10040004 0000002a 15 HALT
#include "common.h"

TEST_START
  li t0, EXIT_ADDR
  li a0, 42
bad:
  sw a0, 0(t0)
  j fail
PASS_FAIL
