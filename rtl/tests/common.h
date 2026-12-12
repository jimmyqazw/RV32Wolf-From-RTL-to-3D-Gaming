// common.h — helpers for the CPU self-checking assembly tests (rtl/tests/*.S)
//
// A test sets gp (x3) to a test number before each check and jumps to
// `fail` on a wrong value. `fail` exits with code (gp << 1) | 1, so the
// failing check number is exit_code >> 1. `pass` exits with code 0.
// Registers t6 (x31) and gp (x3) are reserved for these macros.
//
// Expected results are written as comments in each .S file and checked
// by run_tests.py:
//   # EXPECT: <summary line>          e.g. EXIT 0, FAULT 2 at {bad}, HALT ECALL
//   # EXPECT_LAST: <last trace line>  {label} -> address, {inst:label} -> word there
//   # EXPECT_STDOUT: <text>           text the program prints via Debug Output
//   # EXPECT_TRACE: <trace line>      the trace must contain this line ({label+N} ok)

#define EXIT_ADDR   0x10040004
#define DEBUG_ADDR  0x10040000
#define DISP_ADDR   0x10010000
#define KEY_ADDR    0x10020000
#define TIMER_ADDR  0x10030000
#define FB_BASE     0x10000000

#define TEST_START  .text; .globl _start; _start: li gp, 0

// CHECK(n, reg, value): test number n, fail unless reg == value
#define CHECK(n, reg, val)  li gp, n; li t6, val; bne reg, t6, fail

// Load the absolute address of a label (no PC-relative tricks)
#define LA_ABS(reg, sym)    lui reg, %hi(sym); addi reg, reg, %lo(sym)

#define PASS_FAIL                                       \
pass:    li t0, EXIT_ADDR;                              \
pass_sw: sw x0, 0(t0);                                  \
1:       j 1b;                                          \
fail:    slli t1, gp, 1; ori t1, t1, 1;                 \
         li t0, EXIT_ADDR;                              \
         sw t1, 0(t0);                                  \
2:       j 2b
