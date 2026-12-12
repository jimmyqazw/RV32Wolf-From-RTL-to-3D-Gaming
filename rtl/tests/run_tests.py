#!/usr/bin/env python3
"""Assemble rtl/tests/*.S and run each program on the whole-CPU testbench.

For every test file:
  1. riscv64-unknown-elf-gcc -> ELF linked at address 0 -> raw binary
  2. binary -> hex (one little-endian 32-bit word per line) for $readmemh
  3. run Vtb_cpu +prog=<hex> +trace=<trace.log>
  4. compare against the expectations written in the .S file:
       # EXPECT: <summary line on stderr>        (required)
       # EXPECT_LAST: <last line of the trace>   (optional)
       # EXPECT_STDOUT: <text in stdout>         (optional)
       # EXPECT_TRACE: <line>                    (optional, repeatable: the
                                                  trace must contain this line)
     In expectations, {label} becomes the label's address, {label+N} the
     address plus N bytes, and {inst:label} the instruction word at that
     label, all as 8 lowercase hex digits.

Exit code 0 if every test passes, 1 otherwise.
"""
import argparse
import pathlib
import re
import subprocess
import sys

CC = "riscv64-unknown-elf-gcc"
OBJCOPY = "riscv64-unknown-elf-objcopy"
NM = "riscv64-unknown-elf-nm"
CFLAGS = [
    "-march=rv32i", "-mabi=ilp32", "-nostdlib", "-nostartfiles", "-static",
    "-Wl,-Ttext=0", "-Wl,--build-id=none", "-Wl,--no-relax",
]


def run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def build(src: pathlib.Path, out: pathlib.Path):
    elf = out / (src.stem + ".elf")
    binf = out / (src.stem + ".bin")
    hexf = out / (src.stem + ".hex")
    r = run([CC, *CFLAGS, f"-I{src.parent}", "-o", str(elf), str(src)])
    if r.returncode != 0:
        raise RuntimeError(f"assemble failed:\n{r.stderr}")
    r = run([OBJCOPY, "-O", "binary", str(elf), str(binf)])
    if r.returncode != 0:
        raise RuntimeError(f"objcopy failed:\n{r.stderr}")
    data = binf.read_bytes()
    data += b"\0" * (-len(data) % 4)
    words = [int.from_bytes(data[i:i + 4], "little") for i in range(0, len(data), 4)]
    hexf.write_text("".join(f"{w:08x}\n" for w in words))

    syms = {}
    for line in run([NM, str(elf)]).stdout.splitlines():
        parts = line.split()
        if len(parts) == 3:
            syms[parts[2]] = int(parts[0], 16)
    return hexf, syms, words


def substitute(text, syms, words):
    def repl(m):
        is_inst, name, offset = m.group(1), m.group(2), m.group(3)
        if name not in syms:
            raise RuntimeError(f"unknown label {{{name}}}")
        addr = syms[name] + (int(offset) if offset else 0)
        if is_inst:
            return f"{words[addr // 4]:08x}"
        return f"{addr:08x}"
    return re.sub(r"\{(inst:)?([A-Za-z_]\w*)(?:\+(\d+))?\}", repl, text)


def expectations(src: pathlib.Path):
    exp = {"EXPECT_TRACE": []}
    for line in src.read_text().splitlines():
        m = re.match(r"\s*#\s*(EXPECT|EXPECT_LAST|EXPECT_STDOUT|EXPECT_TRACE):\s*(.*?)\s*$", line)
        if m:
            if m.group(1) == "EXPECT_TRACE":
                exp["EXPECT_TRACE"].append(m.group(2))
            else:
                exp[m.group(1)] = m.group(2)
    if "EXPECT" not in exp:
        raise RuntimeError("missing '# EXPECT:' line")
    return exp


def run_test(sim, src, out):
    hexf, syms, words = build(src, out)
    exp = expectations(src)
    trace = out / (src.stem + ".trace")
    r = run([str(sim), f"+prog={hexf}", f"+trace={trace}", "+max=2000000"], timeout=120)

    summary = [l for l in r.stderr.splitlines()
               if re.match(r"(EXIT|HALT|FAULT|TIMEOUT)\b", l)]
    got_summary = summary[-1] if summary else f"<no summary> stderr={r.stderr.strip()!r}"
    errors = []

    want = substitute(exp["EXPECT"], syms, words)
    if got_summary != want:
        errors.append(f"summary: got '{got_summary}', expected '{want}'")

    lines = trace.read_text().splitlines() if trace.exists() else []

    for t in exp["EXPECT_TRACE"]:
        want = substitute(t, syms, words)
        if want not in lines:
            errors.append(f"trace has no line\n      {want}")

    if "EXPECT_LAST" in exp:
        last = lines[-1] if lines else "<empty trace>"
        want = substitute(exp["EXPECT_LAST"], syms, words)
        if last != want:
            errors.append(f"last trace line:\n      got      {last}\n      expected {want}")

    if "EXPECT_STDOUT" in exp and exp["EXPECT_STDOUT"] not in r.stdout:
        errors.append(f"stdout does not contain {exp['EXPECT_STDOUT']!r}: {r.stdout!r}")

    return errors, got_summary, trace


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sim", required=True, type=pathlib.Path)
    ap.add_argument("--out", required=True, type=pathlib.Path)
    ap.add_argument("tests", nargs="+", type=pathlib.Path)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    failed = 0
    for src in sorted(args.tests):
        try:
            errors, summary, trace = run_test(args.sim, src, args.out)
        except Exception as e:  # build or setup problem counts as a failure
            errors, summary, trace = [str(e)], "", None
        if errors:
            failed += 1
            print(f"FAIL  {src.name}")
            for e in errors:
                print(f"      {e}")
            if trace:
                print(f"      trace: {trace}")
        else:
            print(f"PASS  {src.name:<22} {summary}")

    total = len(args.tests)
    print(f"\n{total - failed} / {total} CPU tests passed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
