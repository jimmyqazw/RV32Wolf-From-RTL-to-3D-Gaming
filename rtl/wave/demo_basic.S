# demo_basic.S — short program for the waveform figure (docs/waveforms.md)
#
# One instruction per cycle; each line touches a different part of the
# datapath: ALU, U-type, store, load, taken branch, JAL and Program Exit.

    .text
    .globl _start
_start:
    addi x1, x0, 5          # 00  x1 = 5
    addi x2, x0, 7          # 04  x2 = 7
    add  x3, x1, x2         # 08  x3 = 12                 (R-type)
    lui  x4, 0x1            # 0c  x4 = 0x00001000         (U-type)
    sw   x3, 0(x4)          # 10  mem[0x1000] = 12        (store)
    lw   x5, 0(x4)          # 14  x5 = 12                 (load)
    beq  x5, x3, skip       # 18  taken -> 0x20           (branch)
    addi x6, x0, 1          # 1c  skipped
skip:
    jal  x7, done           # 20  x7 = 0x24, -> 0x28      (jump + link)
    addi x6, x0, 2          # 24  skipped
done:
    lui  x8, 0x10040        # 28  x8 = 0x10040000
    sw   x0, 4(x8)          # 2c  Program Exit, code 0 -> halt
