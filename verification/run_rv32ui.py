#!/usr/bin/env python3
"""Build the official riscv-tests rv32ui suite for rv32wolf and run it.

Each test is assembled with our own environment (verification/riscv-tests-env:
results go to Program Exit instead of ECALL, no CSRs), linked at address 0,
and run on a simulator given as a command template:

    {hex}    program as one 32-bit little-endian word per line ($readmemh)
    {bin}    program as a raw binary (spec 14.1)
    {trace}  where to write the commit trace

Examples:
    # RTL whole-CPU testbench
    run_rv32ui.py --cmd "rtl/build/tb_cpu/Vtb_cpu +prog={hex} +trace={trace}"
    # Rust emulator (spec 14.4 command line)
    run_rv32ui.py --cmd "emulator/target/release/rv32wolf-emu {bin} --trace {trace} --headless"

A test passes when the simulator prints "EXIT 0" on stderr (spec 12.4).
"EXIT n" means check number n >> 1 failed. Excluded per spec 7.4:
fence_i (needs Zifencei) and ma_data (we fault on misaligned access).
Exit code 0 if every test passes, 1 otherwise.
"""
import argparse
import pathlib
import re
import shlex
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
RISCV_TESTS = ROOT / "third_party" / "riscv-tests"
ENV = ROOT / "verification" / "riscv-tests-env"

CC = "riscv64-unknown-elf-gcc"
OBJCOPY = "riscv64-unknown-elf-objcopy"
CFLAGS = [
    "-march=rv32i", "-mabi=ilp32", "-nostdlib", "-nostartfiles", "-static",
    "-Wl,--build-id=none", "-Wl,--no-relax",
]

EXCLUDED = {"fence_i", "ma_data"}


def rv32ui_tests():
    """Test names in the order of the official Makefrag."""
    makefrag = (RISCV_TESTS / "isa" / "rv32ui" / "Makefrag").read_text()
    m = re.search(r"rv32ui_sc_tests\s*=\s*\\\n(.*?)\n\s*\n", makefrag, re.S)
    if not m:
        sys.exit("cannot parse rv32ui Makefrag")
    return m.group(1).replace("\\", " ").split()


def build(name, out):
    src = RISCV_TESTS / "isa" / "rv32ui" / f"{name}.S"
    elf, binf, hexf = (out / f"rv32ui-{name}{ext}" for ext in (".elf", ".bin", ".hex"))
    cmd = [CC, *CFLAGS, f"-I{ENV}", f"-I{RISCV_TESTS / 'isa' / 'macros' / 'scalar'}",
           f"-T{ENV / 'link.ld'}", "-o", str(elf), str(src)]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"build failed:\n{r.stderr}")
    subprocess.run([OBJCOPY, "-O", "binary", str(elf), str(binf)], check=True)
    data = binf.read_bytes()
    data += b"\0" * (-len(data) % 4)
    hexf.write_text("".join(
        f"{int.from_bytes(data[i:i + 4], 'little'):08x}\n" for i in range(0, len(data), 4)))
    return binf, hexf


def run(name, template, out, timeout):
    binf, hexf = build(name, out)
    trace = out / f"rv32ui-{name}.trace"
    cmd = template.format(hex=hexf, bin=binf, trace=trace)
    r = subprocess.run(shlex.split(cmd), capture_output=True, text=True, timeout=timeout)
    summary = [l for l in r.stderr.splitlines() if re.match(r"(EXIT|HALT|FAULT|TIMEOUT)\b", l)]
    return (summary[-1] if summary else f"<no summary: {r.stderr.strip()[-200:]!r}>"), trace


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--cmd", required=True, help="simulator command template")
    ap.add_argument("--out", default=str(ROOT / "verification" / "build" / "rv32ui"))
    ap.add_argument("--timeout", type=int, default=120)
    ap.add_argument("tests", nargs="*", help="run only these tests (default: all)")
    args = ap.parse_args()

    if not (RISCV_TESTS / "isa").is_dir():
        sys.exit("third_party/riscv-tests is missing: run\n"
                 "  git submodule update --init third_party/riscv-tests")

    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    names = args.tests or [t for t in rv32ui_tests() if t not in EXCLUDED]

    failed = []
    for name in names:
        try:
            summary, trace = run(name, args.cmd, out, args.timeout)
        except Exception as e:
            summary, trace = f"ERROR {e}", None
        ok = summary == "EXIT 0"
        detail = ""
        m = re.match(r"EXIT (\d+)$", summary)
        if not ok and m:
            detail = f"  (check #{int(m.group(1)) >> 1} failed)"
        print(f"{'PASS' if ok else 'FAIL'}  rv32ui-{name:<8} {summary}{detail}")
        if not ok:
            failed.append(name)
            if trace:
                print(f"      trace: {trace}")

    skipped = sorted(EXCLUDED) if not args.tests else []
    print(f"\n{len(names) - len(failed)} / {len(names)} rv32ui tests passed"
          + (f" (excluded per spec 7.4: {', '.join(skipped)})" if skipped else ""))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
