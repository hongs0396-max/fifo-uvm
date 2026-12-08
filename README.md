# Synchronous FIFO: UVM Verification Environment

[한국어](README.ko.md)

A UVM environment for an 8-bit × 4-word synchronous FIFO. It replaces a Verilog
testbench whose reference model depended on the DUT's own `full` / `empty` outputs.

**Individual work** · SystemVerilog, UVM-1.2, Synopsys VCS W-2024.09-SP1 · Sep 2026

## Problem with the previous testbench

The FIFO was first checked with a Verilog testbench (256 random cycles, 113 pops,
0 ordering errors). Its reference model only stored or compared data when the DUT
said it could:

```verilog
if (!full & push) compare_buffer[push_cnt] = wdata;
if (!empty & pop) if (compare_buffer[pop_cnt] == rdata) ...
```

Because the model used the DUT's `full` / `empty` as its own conditions, a wrong flag
would be copied by the model and still pass. For example, if `full` went high one entry
early, the model would also skip the write and the data order would still match.
Only data ordering was really checked; the flags were not.

## Environment

```
fifo_test
└─ fifo_environment
   ├─ fifo_agent
   │  ├─ sequencer
   │  ├─ driver   ── drives push / pop / wdata on the negedge
   │  └─ monitor  ── samples through a clocking block (#1step) ─┐ analysis_port
   ├─ fifo_scoreboard  ◀───────────────────────────────────────┤
   └─ fifo_coverage    ◀───────────────────────────────────────┘
```

- **Scoreboard reference model:** an independent queue `ref_q`. Expected flags come
  from the queue size (`exp_empty = size == 0`, `exp_full = size == DEPTH`). The DUT's
  outputs are never used as conditions, either for checking or for updating the queue.
- **Checks on every transaction:** `full`, `empty`, and on a valid pop, `rdata` against
  the head of the queue.
- **Monitor sampling:** `rdata` is a combinational read of `mem[rptr]`, and `rptr` changes
  on the clock edge. Sampling with `#1step` (preponed) captures the value that was
  actually popped instead of the next one.
- **Sequences:** `fifo_fill_seq` (8 pushes, overflow), `fifo_drain_seq` (8 pops,
  underflow), `fifo_rand_seq` (300 random push / pop / data).
- **Coverage:** `{push, pop}` combinations, push while full, pop while empty, and the
  push / pop combinations crossed with `full` and with `empty`.

## Results

![VCS result log](img/vcs_result_log.png)

| | Count |
|---|---|
| Pass / fail | **829 / 0** |
| Flag checks (`full` + `empty`) | 632 = 316 samples × 2 (1 reset check + 315 transactions) |
| Data checks (`rdata`) | 197 = drain 4 + random 193 |
| Functional coverage | 100 % for all four reported items |

The log also shows the guards working: with a depth of 4, 8 pushes stored only 4 entries
(the write pointer stopped and `full` stayed high), and the following 8 pops returned
only those 4 entries.

| Item | Previous Verilog TB | UVM |
|---|---|---|
| Data order / wrap-around | Checked | Checked |
| `full` / `empty` correctness | Not checked (self-reference) | Checked (632) |
| Pointer behavior on overflow / underflow | Not checked | Checked |
| Coverage measurement | None | Functional coverage |

## Files

```
rtl/fifo.v            FIFO (register_file + control_unit), WIDTH = 2 → depth 4
tb/tb_fifo_uvm.sv     interface, sequences, agent, scoreboard, coverage, test, top
```

## Run

Example with Synopsys VCS:

```bash
vcs -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps -kdb -debug_access+all \
    rtl/fifo.v tb/tb_fifo_uvm.sv
./simv +UVM_TESTNAME=fifo_test
```

The `$fsdbDumpfile` / `$fsdbDumpvars` calls need Verdi. Remove them to run without it.

## Limitations and next steps

- **Simultaneous push / pop when full:** the RTL drops the push and only pops. This
  differs from the common choice (pop and push together), and there is no written spec
  for it. Next: fix the behavior in a spec and check it with SVA.
- **Coverage still samples the DUT's flags:** `cp_full` / `cp_empty` use the DUT outputs,
  and the bins are few, so 100 % was reached on the first run. Next: sample the expected
  flags from the scoreboard and add occupancy and transition bins.
- **`DEPTH` is hard-coded in the scoreboard:** changing `WIDTH` would give wrong
  expectations. Next: pass it through `uvm_config_db` and run WIDTH 2 / 3 / 4 regressions.
- **Reset and reproducibility:** only the initial reset is tested, and the random seed
  was not recorded.
