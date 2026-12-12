#!/usr/bin/env python3
"""make_waves.py — waveforms of the demo programs in rtl/wave/

For each demo program:
  1. assemble it (same flow as tests/run_tests.py)
  2. run it on the waveform build of the CPU testbench (+wave=<file.vcd>)
  3. check a few values in the VCD at the cycles that matter, so the figures
     in the docs are known to show correct behaviour
  4. draw the main signals as an SVG timing diagram

The VCD files can also be opened in GTKWave with wave/cpu.gtkw:
    gtkwave build/waves/demo_basic.vcd wave/cpu.gtkw

Usage:
    make_waves.py --sim build/tb_cpu_wave/Vtb_cpu_wave --out build/waves --svg-dir ../docs/img
"""

import argparse
import html
import pathlib
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tests"))
from run_tests import build  # noqa: E402  (same assemble flow as the CPU tests)

OBJDUMP = "riscv64-unknown-elf-objdump"
PERIOD = 1000          # clock period in VCD time units (10 ns at 10 ps)
LINGER = 2             # extra cycles drawn after halt / fault

TB = "TOP.tb_cpu."
DUT = "TOP.tb_cpu.dut."

# (label, VCD signal, format, qualifier)
#   format: clk | bit | hex | dec | reg | be | asm
#   qualifier: values are drawn grey when this condition is false
ROWS = [
    ("clk",         TB + "clk",         "clk", None),
    ("rst_n",       TB + "rst_n",       "bit", None),
    ("pc",          DUT + "pc",         "hex", None),
    ("inst",        TB + "imem_rdata",  "hex", None),
    ("(asm)",       DUT + "pc",         "asm", "tr_valid"),
    ("alu_y",       DUT + "alu_y",      "hex", "tr_valid"),
    ("take",        DUT + "take",       "bit", None),
    ("next_pc",     DUT + "next_pc",    "hex", "tr_valid"),
    ("rf_we",       DUT + "rf_we",      "bit", None),
    ("rd",          DUT + "rd_addr",    "reg", "rf_we"),
    ("wb_data",     DUT + "wb_data",    "hex", "rf_we"),
    ("dmem_valid",  TB + "dmem_valid",  "bit", None),
    ("dmem_we",     TB + "dmem_we",     "bit", None),
    ("dmem_addr",   TB + "dmem_addr",   "hex", "dmem_valid"),
    ("dmem_be",     TB + "dmem_be",     "be",  "dmem_valid"),
    ("dmem_wdata",  TB + "dmem_wdata",  "hex", "store"),
    ("dmem_rdata",  TB + "dmem_rdata",  "hex", "load"),
    ("halt",        TB + "halt",        "bit", None),
    ("fault",       TB + "fault",       "bit", None),
    ("fault_cause", TB + "fault_cause", "dec", "fault"),
    ("tr_valid",    TB + "tr_valid",    "bit", None),
]

# Values checked at the cycle where the CPU executes the instruction at `pc`
# (sampled at that cycle's negedge, as the host does).
DEMOS = {
    "demo_basic": {
        "title": "demo_basic: ALU, store, load, taken branch, JAL, Program Exit",
        "summary": "EXIT 0",
        "pcs": [0x00, 0x04, 0x08, 0x0C, 0x10, 0x14, 0x18, 0x20, 0x28, 0x2C],
        "checks": {
            0x08: {"rf_we": 1, "rd_addr": 3, "wb_data": 12},
            0x0C: {"rf_we": 1, "rd_addr": 4, "wb_data": 0x1000},
            0x10: {"dmem_valid": 1, "dmem_we": 1, "dmem_addr": 0x1000,
                   "dmem_be": 0xF, "dmem_wdata": 12, "rf_we": 0},
            0x14: {"dmem_valid": 1, "dmem_we": 0, "dmem_addr": 0x1000,
                   "dmem_rdata": 12, "rf_we": 1, "rd_addr": 5, "wb_data": 12},
            0x18: {"take": 1, "next_pc": 0x20, "rf_we": 0},
            0x20: {"take": 1, "next_pc": 0x28, "rf_we": 1, "rd_addr": 7, "wb_data": 0x24},
            0x2C: {"dmem_valid": 1, "dmem_we": 1, "dmem_addr": 0x10040004,
                   "halt": 1, "fault": 0},
        },
        "after": {"halt": 1, "fault": 0, "pc": 0x2C},
        "highlight": {0x2C: "#e8f5e9"},
    },
    "demo_fault": {
        "title": "demo_fault: misaligned LW -> FAULT cause 2, CPU stays stopped",
        "summary": "FAULT 2 at 0000000c",
        "pcs": [0x00, 0x04, 0x08, 0x0C],
        "checks": {
            0x08: {"dmem_valid": 1, "dmem_we": 1, "dmem_addr": 0x1000, "dmem_wdata": 99},
            0x0C: {"fault": 1, "fault_cause": 2, "halt": 0,
                   "dmem_valid": 0, "rf_we": 0},
        },
        "after": {"fault": 1, "fault_cause": 2, "halt": 0, "pc": 0x0C},
        "highlight": {0x0C: "#fdecea"},
    },
}


# ---------------------------------------------------------------------------
# VCD
# ---------------------------------------------------------------------------
class Vcd:
    """Minimal VCD reader: signal name -> sorted list of (time, int value)."""

    def __init__(self, path):
        self.changes = {}
        ids = {}
        scope = []
        t = 0
        lines = iter(pathlib.Path(path).read_text().splitlines())
        for line in lines:
            tok = line.split()
            if not tok:
                continue
            if tok[0] == "$scope":
                scope.append(tok[2])
            elif tok[0] == "$upscope":
                scope.pop()
            elif tok[0] == "$var":
                name = ".".join(scope + [tok[4]])
                ids.setdefault(tok[3], []).append(name)
                self.changes[name] = []
            elif tok[0].startswith("#"):
                t = int(tok[0][1:])
            elif tok[0][0] in "bB":
                self._set(ids, tok[1], t, tok[0][1:])
            elif tok[0][0] in "01xzXZ" and not tok[0].startswith("$"):
                self._set(ids, tok[0][1:], t, tok[0][0])
        self.end = t

    def _set(self, ids, code, t, bits):
        if code not in ids:
            return
        v = int(bits.replace("x", "0").replace("z", "0").replace("X", "0").replace("Z", "0"), 2)
        for name in ids[code]:
            ch = self.changes[name]
            if ch and ch[-1][0] == t:
                ch[-1] = (t, v)
            elif not ch or ch[-1][1] != v:
                ch.append((t, v))

    def at(self, name, t):
        val = 0
        for ct, v in self.changes[name]:
            if ct > t:
                break
            val = v
        return val

    def segments(self, name, t_end):
        """[(t0, t1, value)] covering 0..t_end."""
        ch = [c for c in self.changes[name] if c[0] < t_end] or [(0, 0)]
        segs = []
        for i, (t0, v) in enumerate(ch):
            t1 = ch[i + 1][0] if i + 1 < len(ch) else t_end
            segs.append((t0, t1, v))
        return segs


def sig(vcd, short, t):
    for prefix in (DUT, TB):
        if prefix + short in vcd.changes:
            return vcd.at(prefix + short, t)
    raise KeyError(short)


def qualifier(vcd, q, t):
    if q is None:
        return True
    if q == "store":
        return sig(vcd, "dmem_valid", t) and sig(vcd, "dmem_we", t)
    if q == "load":
        return sig(vcd, "dmem_valid", t) and not sig(vcd, "dmem_we", t)
    return bool(sig(vcd, q, t))


# ---------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------
def check(vcd, demo):
    errors = []
    negedges = range(PERIOD, vcd.end + 1, PERIOD)
    executed = [t for t in negedges if sig(vcd, "tr_valid", t)]
    pcs = [sig(vcd, "pc", t) for t in executed]
    if pcs != demo["pcs"]:
        errors.append(f"executed PCs {[hex(p) for p in pcs]} != {[hex(p) for p in demo['pcs']]}")
    for t, pc in zip(executed, pcs):
        for name, want in demo["checks"].get(pc, {}).items():
            got = sig(vcd, name, t)
            if got != want:
                errors.append(f"pc {pc:08x}: {name} = {got:#x}, expected {want:#x}")
    after = [t for t in negedges if executed and t > executed[-1]]
    if len(after) < LINGER:
        errors.append(f"only {len(after)} cycles recorded after the stop")
    for t in after:
        if sig(vcd, "tr_valid", t) or sig(vcd, "dmem_valid", t):
            errors.append(f"t={t}: CPU still active after the stop")
        for name, want in demo["after"].items():
            if sig(vcd, name, t) != want:
                errors.append(f"t={t}: after the stop {name} = {sig(vcd, name, t):#x}, expected {want:#x}")
    return errors


# ---------------------------------------------------------------------------
# SVG timing diagram
# ---------------------------------------------------------------------------
LABEL_W = 110
CYCLE_W = 104
ROW_H = 24
TOP = 52


def fmt(kind, v):
    if kind == "hex":
        return f"{v:08x}"
    if kind == "reg":
        return f"x{v}"
    if kind == "be":
        return f"{v:04b}"
    return str(v)


def disasm(elf):
    out = subprocess.run([OBJDUMP, "-d", "-M", "no-aliases,numeric", str(elf)],
                         capture_output=True, text=True, check=True).stdout
    table = {}
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) >= 3 and parts[0].strip().endswith(":"):
            addr = int(parts[0].strip()[:-1], 16)
            text = parts[2].strip() + (" " + parts[3].split("#")[0].strip() if len(parts) > 3 else "")
            text = text.split("<")[0].strip()
            table[addr] = text
    return table


def draw(vcd, demo, asm, path):
    t_end = vcd.end
    width = LABEL_W + t_end * CYCLE_W // PERIOD + 20
    height = TOP + len(ROWS) * ROW_H + 30
    x = lambda t: LABEL_W + t * CYCLE_W / PERIOD  # noqa: E731
    o = []
    o.append(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" '
             f'width="{width}" height="{height}" font-family="Helvetica, Arial, sans-serif">')
    o.append(f'<rect width="{width}" height="{height}" fill="#ffffff"/>')
    o.append(f'<text x="12" y="24" font-size="15" font-weight="bold" fill="#1a202c">'
             f'{html.escape(demo["title"])}</text>')

    # highlighted cycles and posedge grid
    for t0 in range(PERIOD // 2, t_end, PERIOD):
        tm = t0 + PERIOD // 2
        if sig(vcd, "tr_valid", tm) and sig(vcd, "pc", tm) in demo["highlight"]:
            color = demo["highlight"][sig(vcd, "pc", tm)]
            o.append(f'<rect x="{x(t0):.1f}" y="{TOP - 6}" width="{CYCLE_W}" '
                     f'height="{len(ROWS) * ROW_H + 6}" fill="{color}"/>')
    for t0 in range(PERIOD // 2, t_end + 1, PERIOD):
        o.append(f'<line x1="{x(t0):.1f}" y1="{TOP - 6}" x2="{x(t0):.1f}" '
                 f'y2="{TOP + len(ROWS) * ROW_H}" stroke="#cbd5e0" stroke-dasharray="3 3"/>')
    o.append(f'<text x="{LABEL_W}" y="{TOP - 14}" font-size="10" fill="#718096">'
             f'dashed lines = rising clock edges (10 ns period); values are sampled mid-cycle</text>')

    for i, (label, name, kind, q) in enumerate(ROWS):
        y0 = TOP + i * ROW_H
        hi, lo, mid = y0 + 4, y0 + ROW_H - 6, y0 + ROW_H / 2 - 1
        if i % 2:
            o.append(f'<rect x="0" y="{y0 - 2}" width="{LABEL_W - 8}" height="{ROW_H}" fill="#f7fafc"/>')
        o.append(f'<text x="{LABEL_W - 12}" y="{mid + 4}" font-size="12" text-anchor="end" '
                 f'font-family="Menlo, Consolas, monospace" fill="#2d3748">{label}</text>')
        segs = vcd.segments(name, t_end)
        if kind in ("clk", "bit"):
            pts = []
            for t0, t1, v in segs:
                yy = hi if v else lo
                pts += [f"{x(t0):.1f},{yy}", f"{x(t1):.1f},{yy}"]
            color = "#2b6cb0" if kind == "clk" else "#2f855a"
            o.append(f'<polyline points="{" ".join(pts)}" fill="none" stroke="{color}" stroke-width="1.6"/>')
            continue
        # Cut each value at the clock edges so every cycle gets its own
        # in-use / not-in-use shading, then merge neighbours that look the same.
        pieces = []
        for t0, t1, v in segs:
            cuts = [t0] + [e for e in range(PERIOD // 2, t1, PERIOD) if e > t0] + [t1]
            for a, b in zip(cuts, cuts[1:]):
                act = qualifier(vcd, q, (a + b) // 2)
                if pieces and pieces[-1][2] == v and pieces[-1][3] == act and pieces[-1][1] == a:
                    pieces[-1] = (pieces[-1][0], b, v, act)
                else:
                    pieces.append((a, b, v, act))
        for t0, t1, v, active in pieces:
            if t1 <= t0:
                continue
            text = (asm.get(v, "") if kind == "asm" else fmt(kind, v))
            x0, x1 = x(t0), x(t1)
            s = min(4, (x1 - x0) / 2)
            fill = "#ebf4ff" if active else "#f5f5f5"
            stroke = "#4a5568" if active else "#cbd5e0"
            o.append(f'<polygon points="{x0:.1f},{mid} {x0 + s:.1f},{hi} {x1 - s:.1f},{hi} '
                     f'{x1:.1f},{mid} {x1 - s:.1f},{lo} {x0 + s:.1f},{lo}" '
                     f'fill="{fill}" stroke="{stroke}" stroke-width="1"/>')
            max_chars = int((x1 - x0 - 8) / 6.4)
            if len(text) > max_chars:
                text = text[:max(0, max_chars - 1)] + "…" if max_chars > 1 else ""
            if text:
                color = "#1a202c" if active else "#a0aec0"
                o.append(f'<text x="{(x0 + x1) / 2:.1f}" y="{mid + 4}" font-size="11" '
                         f'text-anchor="middle" font-family="Menlo, Consolas, monospace" '
                         f'fill="{color}">{html.escape(text)}</text>')

    yl = TOP + len(ROWS) * ROW_H + 20
    o.append(f'<rect x="{LABEL_W}" y="{yl - 10}" width="26" height="12" fill="#ebf4ff" stroke="#4a5568"/>')
    o.append(f'<text x="{LABEL_W + 32}" y="{yl}" font-size="11" fill="#4a5568">value in use</text>')
    o.append(f'<rect x="{LABEL_W + 120}" y="{yl - 10}" width="26" height="12" fill="#f5f5f5" stroke="#cbd5e0"/>')
    o.append(f'<text x="{LABEL_W + 152}" y="{yl}" font-size="11" fill="#4a5568">'
             f'value present but not used (e.g. wb_data while rf_we = 0)</text>')
    o.append("</svg>")
    path.write_text("\n".join(o) + "\n")


# ---------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sim", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--svg-dir", required=True)
    args = ap.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    svg_dir = pathlib.Path(args.svg_dir)

    failed = 0
    for stem, demo in DEMOS.items():
        hexf, _, _ = build(HERE / f"{stem}.S", out)
        vcd_path = out / f"{stem}.vcd"
        r = subprocess.run([args.sim, f"+prog={hexf}", f"+trace={out / (stem + '.trace')}",
                            f"+wave={vcd_path}", f"+linger={LINGER}", "+max=1000"],
                           capture_output=True, text=True, timeout=60)
        summary = r.stderr.strip().splitlines()[0] if r.stderr.strip() else ""
        vcd = Vcd(vcd_path)
        errors = check(vcd, demo)
        if summary != demo["summary"]:
            errors.insert(0, f"summary '{summary}', expected '{demo['summary']}'")
        svg = svg_dir / f"wave_{stem}.svg"
        draw(vcd, demo, disasm(out / f"{stem}.elf"), svg)
        if errors:
            failed += 1
            print(f"FAIL {stem}")
            for e in errors:
                print(f"     {e}")
        else:
            print(f"PASS {stem}  ({vcd_path}, {svg})")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
