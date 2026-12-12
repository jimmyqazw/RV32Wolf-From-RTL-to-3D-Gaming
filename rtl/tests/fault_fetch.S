# fault_fetch.S — jumping to 0x01000000 (outside RAM) is fine for the JALR itself;
#                 the next fetch is cause 4 with inst = 00000000
# EXPECT: FAULT 4 at 01000000
# EXPECT_LAST: 01000000 00000000 01000000 0 00000000 00000000 00000000 0 FAULT:4
#include "common.h"

TEST_START
  li t0, 0x01000000
  jr t0
  j fail
PASS_FAIL
