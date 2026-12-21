# hfim-template-c906-baremetal-rtl

openC906 (T-Head XuanTie C906, RV64GC) bare metal on HFIM's RTL backend.
The core is the Verilog design itself, verilated by
[hfim-sim-rtl](https://github.com/HI-REST/hfim-sim-rtl), and each fault is
one bit of one of its flip-flops at one clock cycle. See the
[RTL backend](https://github.com/HI-REST/hfim/blob/main/docs/backends/rtl.md) page.

The board has the memory map of QEMU virt, as the
[nezha-c906-qemu](https://github.com/HI-REST/hfim-template-nezha-c906-qemu)
template uses it, so the same ELF runs on QEMU's `c906fdv` and here. A
campaign on x1..x31 (`gpr.yaml`) also writes `faultlist_qemu.csv`: each
fault as `xN` at the instructions retired from `fim_init` (`instret`), which
a QEMU campaign of the same ELF replays with `faultlist_csv` (HFIM 1.22.0).

## What you need

- HFIM 1.22.0 or later, and `riscv64-unknown-elf-gcc` on `PATH`
  (Debian's `gcc-riscv64-unknown-elf`).
- hfim-sdk 1.6 or later (it builds `--arch riscv64`).
- The simulator package hfim-sim-rtl 0.5.0, which counts the
  instructions before a fault exactly (`instret`), says whether a masked
  run ends in the golden's state (`masked_state`) and prunes the registers
  the golden never reads: `hfim sim install rtl` (or
  `--path <hfim-sim-rtl checkout>`). It builds the docker image, or with
  `HFIM_RUNTIME=native` (as on a Server) Verilator and the testbenches on
  the host, without root (about 100 s with 8 jobs once Verilator is built).

## Run

```sh
hfim run campaigns/mmult/register.yaml   # 200 flips over every flip-flop of the core
hfim run campaigns/mmult/gpr.yaml        # 200 flips in x1..x31
```

`mmult` multiplies two 16x16 integer matrices (the hfim benchmark): its
golden takes 108,325 cycles (59,199 instructions; `fim_init` is fetched at
cycle 9,362) and about 6 to 10 s of one core. With the package's
checkpoints (hfim-sim-rtl 0.4.0 and later) a row starts from the golden's
state before its cycle and a masked fault often stops early, so the 200
rows take about 5 minutes on four workers; a row that hangs runs to the
cycle budget, 10x the golden's cycles, about 80 s. The campaigns state
`timeout: 600` for that reason.

## The board

`board.yaml` names `hfim-rtl-c906`: openC906 at commit b0c06eb in its
default configuration, with 64 MiB of RAM at 0x80000000 (the reset vector
is the ELF's entry), the exit device `fim_exit()` writes at 0x100000 and a
UART transmit register at 0x10000000. `startup/riscv64/` is the QEMU
template's, plus one line: it turns on the C906's I-cache, return stack,
branch predictor and BTB (MHCR), which cuts the cycles 2.6 times. The
D-cache stays off, so what the testbench reads from its memory at the end
is what the core wrote.

**Crash policy.** The run ends as `crash` at the first exception the core
takes (illegal instruction, access fault: the bus answers an address
outside the map with an error, misaligned access, ...): the program has no
trap handler, `mtvec` is 0, so whatever follows is the core fetching from
0x0. The QEMU C906 template has the same program and no handler either,
and there an unhandled trap jumps to `mtvec` and loops until the
campaign's timeout: the same fault is `crash` here and `timeout` on QEMU.
A campaign that compares the two backends maps an RTL `crash` (trap) to a
QEMU `timeout` only where QEMU is seen to have trapped (its `mcause` and
`pc` at the timeout).

## Campaign settings that differ from QEMU

- `arch: riscv64` (in `mmult.yaml`) picks the package's openC906 design;
  the same package runs PicoRV32 for `arch: riscv32`.
- `target_registers` names the design's state elements: `all`, an
  instance path below `c906_top`
  (`x_cpu_top.x_aq_top_0.x_aq_core.x_aq_rtu_top.x_aq_rtu_retire.retire_vld`),
  or an integer register by its ISA name, `x1` to `x31`. The list is the
  package's `share/c906/targets.json`: the 4,317 flip-flops (30,128 bits);
  the cache arrays are no targets.
- A seeded draw leaves out the 317 targets Yosys finds dead with the
  board's ties (the debug module, the vector unit's fields, the PLIC's
  bus); `include_pruned_targets: true` draws them too.
- The instant (`instruction_count` and `cycle` in `injections.csv`) is a
  clock cycle from the release of reset, not an instruction count;
  `instret` is the instructions the core retired from `fim_init` to the
  fault, the same point of the program on QEMU.
- `results.txt` gives each outcome's interval (Wilson, 95%), and the rates
  over every chosen bit when the draw pruned some. `sampling:` (the
  adaptive stop) is refused on RTL.
- What the program writes to the UART is the run's output, as on QEMU;
  the observables decide `sdc`.
