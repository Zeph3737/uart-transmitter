"""Test the UART transmitter, then check that the tests catch broken copies.

Needs Python 3.10+ and Icarus Verilog (iverilog and vvp on PATH).
"""
import csv
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RTL = ROOT / "rtl" / "uart_tx.v"
OUT = ROOT / "results"

# Each broken copy is made by exact text replacement in a temporary folder.
FAULTS = {
    "reversed_bit_order": [("data_reg[0]", "data_reg[7]"),
                           ("data_reg[bit_index + 3'd1]", "data_reg[3'd6 - bit_index]")],
    "bit_one_clock_too_long": [("8'd15 : 8'd191", "8'd16 : 8'd192")],
    "speeds_swapped": [("8'd15 : 8'd191", "8'd191 : 8'd15")],
    "missing_stop_bit": [("state <= STOP;", "state <= IDLE;")],
    "data_not_copied": [("data_reg[bit_index + 3'd1]", "data[bit_index + 3'd1]")],
    "speed_not_copied": [("baud_reg ? 8'd15", "baud_sel ? 8'd15")],
    "restarts_while_busy": [("end else begin\n            case (state)",
                             "end else if (start) begin data_reg <= data; baud_reg <= baud_sel;"
                             " clk_count <= 0; bit_index <= 0; tx <= 0; state <= START;"
                             "\n        end else begin\n            case (state)")],
    "reset_ignored_while_busy": [("if (rst) begin", "if (rst && state !== START && state !== DATA"
                                  " && state !== STOP) begin")],
}


def run(args, cwd, timeout=300):
    r = subprocess.run(args, cwd=cwd, text=True, capture_output=True, timeout=timeout)
    if r.returncode:
        sys.exit(f"{' '.join(args)} failed\n{r.stdout}{r.stderr}")
    return r.stdout + r.stderr


def simulate(source, bench="tb_uart_tx"):
    with tempfile.TemporaryDirectory(prefix="uart_") as tmp:
        (Path(tmp) / "uart_tx.v").write_text(source, encoding="utf-8")
        (Path(tmp) / "tb.v").write_text((ROOT / "sim" / f"{bench}.v").read_text(encoding="utf-8"),
                                        encoding="utf-8")
        log = run(["iverilog", "-g2001", "-Wall", "-s", bench, "-o", "sim.vvp",
                   "tb.v", "uart_tx.v"], tmp)
        log += run(["vvp", "sim.vvp"], tmp)
        vcd = Path(tmp) / "uart_0x53.vcd"
        return log, vcd.read_text() if vcd.exists() else ""


def main():
    OUT.mkdir(exist_ok=True)
    good = RTL.read_text(encoding="utf-8")
    sources = {}
    for name, edits in FAULTS.items():
        broken = good
        for old, new in edits:
            if broken.count(old) != 1:
                sys.exit(f"{name}: expected exactly one match for {old!r}")
            broken = broken.replace(old, new)
        sources[name] = broken

    # Every simulation has its own temporary folder, so they can run together.
    with ThreadPoolExecutor(max_workers=4) as pool:
        design = pool.submit(simulate, good)
        wave = pool.submit(simulate, good, "tb_wave")
        faulty = {name: pool.submit(simulate, src) for name, src in sources.items()}
    log, _ = design.result()
    print(log)
    (OUT / "test_log.txt").write_text(log, encoding="utf-8")
    ok = "PASS" in log.splitlines()

    rows = []
    for name, job in faulty.items():
        flog, _ = job.result()
        failed = [l.split()[1] for l in flog.splitlines()
                  if l.startswith("RESULT") and l.endswith("fail")]
        caught = bool(failed) or "FAIL timeout" in flog
        rows.append({"fault": name, "caught": "yes" if caught else "NO",
                     "failing_tests": " ".join(failed)})
        print(f"{name:26} caught={rows[-1]['caught']:3} {rows[-1]['failing_tests']}")
    with (OUT / "faults.csv").open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)

    _, vcd = wave.result()
    (OUT / "uart_0x53.vcd").write_text(vcd, encoding="utf-8")
    ok = ok and all(r["caught"] == "yes" for r in rows)
    print("ALL GOOD" if ok else "PROBLEM FOUND")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
