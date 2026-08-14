# RO-PUF Project Report

## 1. Objective

Design and simulate a Ring Oscillator Physical Unclonable Function (RO-PUF) in Verilog, targeting the Intel MAX 10 FPGA family, and verify correct behavior through RTL simulation — without access to physical hardware.

## 2. Background: What problem does an RO-PUF solve?

Digital keys and device IDs are normally stored in memory, which makes them vulnerable to extraction, cloning, or tampering. A PUF instead derives a unique identifier from the physical device itself — specifically, from microscopic, uncontrollable variations introduced during semiconductor manufacturing (variations in doping concentration, oxide thickness, wire width, etc.). Because these variations are effectively random and not intentionally designed, they are extremely difficult for an attacker to predict, extract, or replicate — even with access to the exact same design files or fabrication process.

A Ring Oscillator PUF specifically exploits variation in **gate propagation delay**: identical-looking ring oscillator circuits, built from the same Verilog and the same standard cells, will run at very slightly different frequencies on different physical chips, purely due to manufacturing noise.

## 3. Architecture

### 3.1 `ro_cell` — single ring oscillator

```
enable ──> NAND ──> NOT ──> NOT ──> ... ──> NOT ──┐
            ↑                                      │
            └──────────────────────────────────────┘
```

- A NAND gate serves two purposes: it closes the feedback loop, and it lets `enable` gate the oscillator on/off (when `enable = 0`, the NAND output is forced high regardless of the loop state, halting oscillation).
- An odd number of inverter stages (parameterized via `NUM_STAGES`) ensures the loop never settles to a stable value — each full trip around the loop inverts the signal an odd number of times, so it can never match its own previous state, forcing continuous toggling.
- Two instances of `ro_cell` are used per bit, with **different** stage counts (5 for `ro_a`, 7 for `ro_b`). Using different stage counts avoids both oscillators being biased identically by shared local variation, which would produce unreliable/noisy race results.

### 3.2 `ro_puf` — top-level module

- Instantiates `NUM_BITS` independent pairs of `ro_a`/`ro_b` oscillators (default: 8).
- Each pair feeds two free-running counters (`count_a`, `count_b`).
- During a fixed measurement window (`MEASURE_CLKS` clock cycles), both counters increment on their respective oscillator's rising edges.
- After the window closes, each response bit is set based on which counter is higher: `response[i] = (count_a[i] > count_b[i])`.
- A simple control FSM (`IDLE → CLEAR → MEASURE → EVAL`) sequences the clear, measurement, and evaluation phases in response to a `start` pulse, and asserts `done` when the response is valid.

### 3.3 Why N independent bit-pairs instead of a longer oscillator chain?

These are two separate design knobs, easy to conflate:
- **Stage count within one ring** (5 vs 7) controls oscillation frequency and how much accumulated gate-delay variation feeds into a *single* race. A longer chain slows the ring down (needed so a clocked digital counter can actually track the toggling) and sums more independent random delay contributions into one measurement, improving signal-to-noise ratio versus a single-gate ring.
- **Number of bit-pairs** (`NUM_BITS`) controls how many independent one-bit comparisons happen in parallel. Each race can only ever answer one binary question ("did A or B win"), so producing an N-bit response requires N independent races — not one longer race.

## 4. Design decisions & fixes made during development

| Issue | Cause | Fix |
|---|---|---|
| Multi-driver conflict on counter registers | Two always blocks (clear logic + counting logic) both tried to drive the same register | Introduced a single `clr_cnt` flag as the sole clear trigger, referenced inside one always block per counter |
| Synthesis error on `$random`/`force`/`release` | These simulation-only constructs aren't synthesizable, and `` `ifndef SYNTHESIS `` alone doesn't reliably strip them under Quartus | Replaced with Quartus-recognized `// synthesis translate_off` / `// synthesis translate_on` pragmas |
| `[TSCALE]` error in Questa | Testbench had a `` `timescale `` directive, design file did not — mixing timed/untimed modules is disallowed | Added matching `` `timescale 1ns/1ps `` to the top of `ro_puf.v` |
| `Zero-delay oscillation loop detected` (fatal) | Gate primitives (`nand`, `not`) had no propagation delay, so the simulator saw an instantaneous infinite loop | Added `#1` delay to each gate primitive, giving the ring a finite propagation time per stage, allowing genuine time-stepped oscillation |

## 5. Toolchain setup notes

- Quartus Prime Pro does not support MAX 10 for synthesis; Cyclone 10 GX was used as a lightweight placeholder device family for simulation-only work.
- Questa Starter Edition requires NativeLink configuration (Assignments → Settings → EDA Tool Settings) pointing at the Questa install path, plus a free node-locked license obtained via Altera's Self Service Licensing Center (SSLC), set via the `SALT_LICENSE_SERVER` environment variable.
- Project files should avoid being placed inside OneDrive-synced folders or directly under a drive root (e.g. `C:\`) — both caused permission errors when Quartus attempted to write project database files.

## 6. Simulation results

Testbench (`ro_puf_tb.v`) exercised 5 challenge values with `MEASURE_CLKS` shortened to 50 cycles for fast iteration:

```
Challenge = 00000000  ->  Response = 01110110
Challenge = 11111111  ->  Response = 11011001
Challenge = 10101010  ->  Response = 11101111
Challenge = 01010101  ->  Response = 11100010
Challenge = 00111100  ->  Response = 00101110
```

Each challenge produced a distinct response, confirming the design correctly differentiates challenges and produces deterministic (in simulation) multi-bit output.

## 7. Known limitations

- Simulation-only jitter is generated via Verilog `$random`, which is a pseudo-random but deterministic (per-seed) function — it approximates timing jitter for simulation purposes but is **not** a substitute for genuine silicon manufacturing variation. Response uniqueness in this simulated environment does not represent true PUF unpredictability; that property can only be validated on physical hardware across multiple chip instances.
- The current design instantiates a dedicated oscillator pair per output bit. More area-efficient designs exist that multiplex a smaller pool of physical rings using the challenge input, at the cost of more complex control logic — not implemented here.
- Not yet synthesized/tested on physical MAX 10 hardware.

## 8. What I learned

- How ring oscillators achieve self-sustaining oscillation through odd-count signal inversion in a feedback loop.
- Why gate propagation delay matters even in simulation, and how zero-delay models break event-driven simulators.
- Practical Verilog synthesis-vs-simulation guarding using vendor-recognized pragmas rather than macros.
- How to resolve multi-driver register conflicts with an explicit single-driver clear signal pattern.
- End-to-end Quartus Prime + Questa toolchain setup, including licensing, NativeLink configuration, and common environment pitfalls (cloud-synced folders, drive-root permissions).
