# SRAM UVM testbench

Study project. The first version was written with Claude (AI); I am working through it line by line and rewriting it.

A small UVM environment that checks a single-port synchronous SRAM with byte enables. Address width and data width are parameters.

## Files (a good reading order)

- `sram.sv` - the design
- `sram_params.sv` - the sizes, shared by the design and the testbench
- `sram_if.sv` - the interface, plus one assertion: rdata holds when there is no read
- `sram_pkg.sv` - all UVM classes: item, sequences, driver, monitor, agent, scoreboard, coverage, env, test
- `tb_top.sv` - clock, design, start of the test
- `Makefile`

## Run

Needs Verilator 5 and the UVM source code (the folder with `uvm_pkg.sv`).

    make UVM_HOME=/path/to/uvm/src            # both sizes
    make run DATA_W=16 ADDR_W=8 SEED=3        # one size, one seed

Each size takes about a minute to build and run. Logs go to `build.log` and `sim.log`.

## What was tested

Verilator 5.055, `make`, seed 1. Both sizes pass with 0 UVM_ERROR:

| ADDR_W | DATA_W | writes | reads | bytes compared | bytes never written |
|---|---|---|---|---|---|
| 6 | 32 | 1045 | 1015 | 3692 | 368 |
| 8 | 16 | 1429 | 1399 | 1978 | 820 |

Reads of bytes that were never written are counted but not compared. All coverpoints and the read/write x address cross reached 100% in both runs.
Both sizes also passed with seeds 2 to 5.

Five bugs were put into copies of `sram.sv` (32-bit, seed 1). `make` failed on all five:

| Bug | Caught by |
|---|---|
| byte enables ignored | scoreboard, 1531 errors |
| lowest address bit ignored | scoreboard, 1723 errors |
| write happens with en=0 | scoreboard, 270 errors |
| write lands one clock late | scoreboard, 157 errors |
| rdata changes on a write | assertion, stops the run |

Before `write_read_seq` was added, the late write was missed by one of the nine seeds tried on the 16-bit size (seed 9). With it, all nine seeds catch it.

To try the first bug:

    sed 's/if (be\[i\]) mem/mem/' sram.sv > /tmp/bug.sv
    make run RTL=/tmp/bug.sv

## Known limits

- Only run on Verilator. It has mostly two-state signals, so unknown (X) values were not really tested.
- UVM is built without DPI. The log shows 26 "component name" warnings for normal names such as `scb`: that check needs regular expressions, and the version without DPI does not support them.
- `DATA_W` must be a multiple of 8, and `ADDR_W` at least 2 for the address bins.
- No reset, no code coverage, no register model. Low coverage is printed but does not fail the run.
