"""Draw docs/waveform.svg from the simulated signals in results/uart_0x53.vcd."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIV = 16
LABELS = ["start"] + [f"d{i}" for i in range(8)] + ["stop"]


def read_vcd(path, wanted):
    ids, changes, now = {}, {n: [] for n in wanted}, 0
    scope = []
    for line in path.read_text().splitlines():
        t = line.split()
        if not t:
            continue
        if t[0] == "$scope":
            scope.append(t[2])
        elif t[0] == "$upscope":
            scope.pop()
        elif t[0] == "$var" and len(scope) == 1 and t[4] in wanted:
            ids[t[3]] = t[4]
        elif re.fullmatch(r"#\d+", t[0]):
            now = int(t[0][1:])
        elif t[0][0] in "01xz" and t[0][1:] in ids:
            changes[ids[t[0][1:]]].append((now, t[0][0]))
    return changes


def value_at(changes, when):
    v = "x"
    for t, new in changes:
        if t > when:
            break
        v = new
    return v


sig = read_vcd(ROOT / "results" / "uart_0x53.vcd", ["clk", "start", "tx", "busy"])
rising = [t for t, v in sig["clk"] if v == "1"]
# Sample just after each rising edge, once registers have updated.
samples = {n: [value_at(sig[n], t + 1000) for t in rising] for n in ("start", "tx", "busy")}
first = samples["tx"].index("0")
bits = [samples["tx"][first + i * DIV + DIV // 2] for i in range(10)]
byte = sum(int(b) << i for i, b in enumerate(bits[1:9]))
assert bits[0] == "0" and bits[9] == "1" and byte == 0x53, (bits, hex(byte))

lead, tail, step, x0 = 6, 8, 5, 90
lo, hi = first - lead, first + 10 * DIV + tail
W, H = x0 + (hi - lo) * step + 30, 330
X = lambda i: x0 + (i - lo) * step


def trace(name, y, h=34):
    pts, last = [], None
    for i in range(lo, hi):
        yy = y if samples[name][i] == "1" else y + h
        if last is not None and yy != last:
            pts.append(f"{X(i)},{last}")
        pts += [f"{X(i)},{yy}", f"{X(i + 1)},{yy}"]
        last = yy
    return " ".join(pts)


o = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" font-family="Segoe UI,Arial,sans-serif">',
     f'<title>UART transmitter sending 0x53</title><rect width="{W}" height="{H}" fill="#fff"/>',
     f'<text x="20" y="32" font-size="20" font-weight="600" fill="#1a1a1a">UART transmitter sending 0x53 at 115,200 baud</text>',
     f'<text x="20" y="54" font-size="13" fill="#555">Simulated in Icarus Verilog. 0x53 = 0101 0011, sent lowest bit first. Each bit lasts 16 clocks (8.68 µs).</text>']
for b in range(10):
    x = X(first + b * DIV)
    fill = "#fdeedd" if b in (0, 9) else ("#eaf1fb" if b % 2 else "#f5f8fd")
    o.append(f'<rect x="{x}" y="78" width="{DIV*step}" height="200" fill="{fill}"/>')
    o.append(f'<text x="{x + DIV*step/2}" y="96" font-size="13" text-anchor="middle" fill="#444">{LABELS[b]}</text>')
    o.append(f'<text x="{x + DIV*step/2}" y="188" font-size="17" font-weight="600" text-anchor="middle" fill="#1f4e8c">{bits[b]}</text>')
for name, y, c in (("start", 108, "#7a7a7a"), ("tx", 196, "#1f4e8c"), ("busy", 238, "#b5561b")):
    yy = y if name != "tx" else 196
    h = 24 if name != "tx" else 30
    o.append(f'<text x="{x0-14}" y="{yy + h/2 + 5}" font-size="15" text-anchor="end" fill="#1a1a1a">{name}</text>')
    o.append(f'<polyline points="{trace(name, yy, h)}" fill="none" stroke="{c}" stroke-width="2.5"/>')
o.append(f'<text x="{X(first)}" y="306" font-size="13" fill="#555">Frame: 10 bits × 16 clocks = 160 clocks = 86.8 µs</text></svg>')
(ROOT / "docs" / "waveform.svg").write_text("\n".join(o), encoding="utf-8")
print("bits on the wire:", "".join(bits), "decoded:", hex(byte))
