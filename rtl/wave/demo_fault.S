# demo_fault.S — misaligned load, for the waveform figure (docs/waveforms.md)
#
# The LW at 0x0c uses address 0x1002 (not a multiple of 4): the CPU reports
# FAULT cause 2 in that same cycle, x3 is not written, dmem_valid stays 0,
# the PC stays at 0x0c and the CPU stays stopped afterwards.

    .text
    .globl _start
_start:
    lui  x1, 0x1            # 00  x1 = 0x00001000
    addi x2, x0, 99         # 04  x2 = 99
    sw   x2, 0(x1)          # 08  mem[0x1000] = 99
    lw   x3, 2(x1)          # 0c  address 0x1002 -> FAULT:2
    addi x4, x0, 1          # 10  never executed
