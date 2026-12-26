# APB Timer with Constrained-Random Verification

[![test](https://github.com/SatyajitPatra06/apb-timer-verification/actions/workflows/test.yml/badge.svg)](https://github.com/SatyajitPatra06/apb-timer-verification/actions/workflows/test.yml)

A 32-bit programmable down-counting timer with an AMBA APB (APB3) slave interface, verified with a
class-based SystemVerilog testbench: constrained-random stimulus, a reference-model scoreboard,
protocol assertions and functional coverage.

## Registers

| Address | Name | Access | Bits |
|---|---|---|---|
| 0x00 | CTRL | RW | [0] EN, [1] PERIODIC, [2] IRQ_EN |
| 0x04 | LOAD | RW | start value of the counter |
| 0x08 | VALUE | RO | current count |
| 0x0C | STATUS | W1C | [0] DONE, set on expiry, cleared by writing 1 |
| 0x10 | PRESCALE | RW | [7:0], the counter moves every PRESCALE+1 clocks |

**Period = (LOAD + 1) × (PRESCALE + 1) clocks.**

## Behaviour

- **One-shot:** counts to zero, sets DONE and clears EN. **Periodic:** reloads and keeps going.
- `irq = DONE && IRQ_EN`, and it stays high until software writes 1 to STATUS.
- New LOAD and PRESCALE values take effect at the next reload, never in the middle of a count.
- An unmapped or unaligned address, or a write to VALUE, returns PSLVERR and changes nothing.
- The slave never inserts wait states, so every transfer takes two clocks.

When a write lands on the same clock as an expiry:

| Write | Result |
|---|---|
| Clear DONE | the new expiry wins, so no event is lost |
| EN=1 in one-shot mode | starts a full new period |
| EN=0 | the timer stops and DONE is still set |

## Testbench

```
generator --mailbox--> driver --> [ apb_timer ] --> monitor --mailbox--> scoreboard --> coverage
                                        |
                                 apb_assertions
```

The scoreboard runs a model of the specification beside the design and compares IRQ, PSLVERR and
read data on every clock. The directed tests also check exact clock counts without using that model.

| Test | Checks |
|---|---|
| register_test | reset values, read/write, unused bits, read-only VALUE |
| error_test | PSLVERR cases, and that a failed write changes nothing |
| oneshot_test | exact period for five LOAD/PRESCALE pairs |
| periodic_test | spacing of consecutive interrupts |
| irq_test | masking, unmasking, clearing |
| reset_test | reset while the timer is running |
| collision_test | the three same-clock cases above |
| random_test | 2,000 random transfers per seed |

## Results

`make test` runs 7 directed tests and 10 random seeds.

- 17 of 17 runs pass.
- All 68 functional coverage bins are hit across the runs together. A single random seed reaches about 90 to 100%.

## Run it

Needs [Verilator](https://verilator.org) 5.050 or newer and z3 (`brew install verilator z3`).

```bash
make test                       # everything
make random SEEDS=50            # more random seeds
make waves TEST=oneshot_test    # open the waveform in GTKWave
```

See [docs/STUDY.md](docs/STUDY.md) for a reading order, questions and exercises.
