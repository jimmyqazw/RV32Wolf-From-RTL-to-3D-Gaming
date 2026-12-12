// riscv_test.h — rv32wolf test environment for the official riscv-tests (docs/spec.md 7.4)
//
// Replaces riscv-tests/env/p/riscv_test.h. The official environment
// initialises CSRs and reports results with ECALL, which our CPU does not
// support (CSR instructions are illegal, ECALL halts). Here:
//   - no CSR set-up at all: execution starts at _start = address 0
//   - PASS writes 0 to Program Exit (0x10040004)
//   - FAIL writes (TESTNUM << 1) | 1 to Program Exit, so the failing test
//     number is exit_code >> 1 (same convention as the official env)
//   - no tohost / fromhost
#ifndef RV32WOLF_RISCV_TEST_H
#define RV32WOLF_RISCV_TEST_H

#define RV32WOLF_EXIT_ADDR 0x10040004

#define RVTEST_RV32U
#define RVTEST_RV64U

#define TESTNUM gp

#define RVTEST_CODE_BEGIN                                               \
        .section .text.init;                                            \
        .align  2;                                                      \
        .globl  _start;                                                 \
_start:

#define RVTEST_CODE_END

#define RVTEST_PASS                                                     \
        li      t0, RV32WOLF_EXIT_ADDR;                                 \
        sw      x0, 0(t0);                                              \
1:      j       1b;

#define RVTEST_FAIL                                                     \
        slli    t1, TESTNUM, 1;                                         \
        ori     t1, t1, 1;                                              \
        li      t0, RV32WOLF_EXIT_ADDR;                                 \
        sw      t1, 0(t0);                                              \
1:      j       1b;

#define EXTRA_DATA

#define RVTEST_DATA_BEGIN                                               \
        EXTRA_DATA                                                      \
        .align  4;                                                      \
        .global begin_signature;                                        \
begin_signature:

#define RVTEST_DATA_END                                                 \
        .align  4;                                                      \
        .global end_signature;                                          \
end_signature:

#endif
