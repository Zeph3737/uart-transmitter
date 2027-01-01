# UART transmitter in Verilog

A transmitter that sends one byte at a time over a single wire at 9,600 or 115,200 baud. It uses the common 8N1 format: one start bit, eight data bits and one stop bit.

**It passed 7,572 checks across 552 simulated frames, including all 256 byte values at both speeds.** The tests also caught all eight deliberately broken versions of the design.

![Sending 0x53](docs/waveform.svg)

## How it works

![State diagram](docs/state-diagram.svg)

| Signal | Direction | Meaning |
| --- | --- | --- |
| `clk` | in | 1.8432 MHz clock |
| `rst` | in | Synchronous reset, active high. Abandons the current frame. |
| `start` | in | Send `data`. Ignored while `busy` is 1. |
| `data[7:0]` | in | Byte to send, copied when the request is accepted |
| `baud_sel` | in | 0 for 9,600 baud, 1 for 115,200 baud |
| `tx` | out | Serial line, 1 when idle |
| `busy` | out | 1 for the whole frame |

The clock divides exactly into both speeds: 192 clocks per bit at 9,600 baud and 16 at 115,200. If `start` stays high, frames follow each other with one idle clock between them.

## Tests

The testbench records the line on every clock, samples the middle of each bit and rebuilds the byte. It never reads the design's internal state.

| Test | What it checks |
| --- | --- |
| `reset_idle` | The line stays high in reset and with no request |
| `first_byte_55` | One frame at each speed |
| `all_256_bytes` | Every byte value at each speed |
| `requests_while_busy` | New requests, data and speed changes do not affect a frame |
| `consecutive_frames` | Five frames in a row, one idle clock apart |
| `reset_mid_frame` | Reset during each of the ten bits, then a clean frame |

A timeout stops the simulation if the design hangs.

### Can the tests catch a real bug?

Each fault below was added to a temporary copy of the design. The tests run in sequence, so a fault can also upset the test after the one that exposes it.

| Fault | Failing tests |
| --- | --- |
| Reversed bit order | All except `reset_idle` |
| Each bit one clock too long | All except `reset_idle` |
| Speeds swapped | All except `reset_idle` |
| Missing stop bit | All except `reset_idle` |
| Data not copied at the start | `requests_while_busy`, `consecutive_frames` |
| Speed not copied at the start | `requests_while_busy`, `consecutive_frames` |
| Restarts while busy | `requests_while_busy`, `consecutive_frames` |
| Reset ignored while busy | `reset_mid_frame` |

The last four faults passed the test of all 256 bytes. Trying every value was not enough. The timing of the inputs mattered too.

## Run it

You need Python 3.10 or newer and Icarus Verilog, with `iverilog` and `vvp` on your PATH.

```sh
python scripts/run_tests.py
python scripts/draw_waveform.py
gtkwave results/uart_0x53.vcd
```

The first command takes a few seconds and writes `results/test_log.txt` and `results/faults.csv`. The second redraws the waveform above from the simulation output.

## Limits

This is a simulation of the Verilog source. It has not been synthesized, timed or run on an FPGA. There is no receiver, parity or FIFO.

## Credits

December 2026. Omar Elgohary chose the project and its scope.
