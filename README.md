# hfim-template-c906-baremetal-rtl

openC906 (T-Head XuanTie C906, RV64GC) bare metal on HFIM's RTL backend.
The core is the Verilog design itself, verilated by
[hfim-sim-rtl](https://github.com/HI-REST/hfim-sim-rtl), and each fault is
one bit of one of its flip-flops (`fault: flop`), of an integer register
(`fault: register`), of a word of its L1 instruction or data cache
(`fault: cache_l1i`, `cache_l1d`) or of a word of the RAM (`fault: memory`)
at one clock cycle. See the
[RTL backend](https://github.com/HI-REST/hfim/blob/main/docs/backends/rtl.md) page.

The board has the memory map of QEMU virt, as the
[nezha-c906-qemu](https://github.com/HI-REST/hfim-template-nezha-c906-qemu)
template uses it, so the same ELF runs on QEMU's `c906fdv` and here. A
campaign on x1..x31 (`gpr.yaml`) or in memory (`memory_bss.yaml`) also
writes `faultlist_qemu.csv`: each fault as `xN` or as its address at the
instructions retired from `fim_init` (`instret`), which a QEMU campaign of
the same ELF replays with `faultlist_csv`.

## What you need

- HFIM 1.24.0 or later (the `flop`, `register`, `memory`, `cache_l1i` and
  `cache_l1d` families), and
  `riscv64-unknown-elf-gcc` on `PATH` (Debian's `gcc-riscv64-unknown-elf`).
- hfim-sdk 1.6 or later (it builds `--arch riscv64`).
- The simulator package hfim-sim-rtl 0.7.0, which lists the core's
  memories (caches, BHT, JTLB) as targets and traces the golden's cache
  lines, on top of 0.6.0's memory faults, lowest sp and RAM reads:
  `hfim setup` in this repository (or `hfim sim install rtl@0.7.0`)
  installs it. In the docker form it downloads the release's prebuilt
  image; with `HFIM_RUNTIME=native` (as on a Server) it builds Verilator
  and the testbenches on the host, without root (openC906's testbench takes
  about 105 s with 8 jobs once Verilator is built: hfim-sim-rtl 0.7.0,
  local). `hfim sim install --path <checkout>` builds a checkout of your
  own instead.

## Run

```sh
hfim run campaigns/mmult/register.yaml      # 200 flips over every flip-flop of the core (fault: flop)
hfim run campaigns/mmult/gpr.yaml           # 200 flips in x1..x31 (fault: register)
hfim run campaigns/mmult/memory_bss.yaml    # 200 flips in .bss: A, B and result (fault: memory)
hfim run campaigns/mmult/memory_stack.yaml  # 200 flips in the live stack (section: .stack-live)
hfim run campaigns/mmult/cache_l1i.yaml     # 200 flips in the I-cache's valid lines (fault: cache_l1i)
hfim run campaigns/mmult/cache_l1d.yaml     # 200 flips in the D-cache's array: all masked, the D-cache is off
```

`mmult` multiplies two 16x16 integer matrices (the hfim benchmark): its
golden takes 108,325 cycles (59,199 instructions; `fim_init` is fetched at
cycle 9,362) and about 9 s of one core (native, local, hfim-sim-rtl 0.7.0). With the package's
checkpoints (hfim-sim-rtl 0.4.0 and later) a row starts from the golden's
state before its cycle and a masked fault often stops early, so the 200
rows take about 5 minutes on four workers (`register.yaml`, native or docker,
local, hfim-sim-rtl 0.7.0: 278 s and 291 s, build and golden included); a
row that hangs runs to the cycle budget, 10x the golden's cycles, about 55 s
(native, local, four workers, mean of 41 hangs). The campaigns state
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
- `fault: flop` (RTL only) with `target_elements` names the design's state
  elements: `all`, an instance path below `c906_top`
  (`x_cpu_top.x_aq_top_0.x_aq_core.x_aq_rtu_top.x_aq_rtu_retire.retire_vld`)
  or a path glob (`"*x_aq_lsu_top*"`). The list is the package's
  `share/c906/targets.json`: the 4,317 flip-flops (30,128 bits) and, from
  hfim-sim-rtl 0.7.0, the 544 memories (caches, BHT, JTLB), which `all`
  leaves out and a name or a glob reaches. `fault: register` names `x1` to `x31` (or ABI
  names), and its rows name `xN` as QEMU's do. Up to HFIM 1.22
  `register.yaml` was `target_types: [register]` with `target_registers:
  [all]`; it draws the same faults as `fault: flop` now.
- `fault: memory` takes QEMU's window keys (`section`, `target_symbol`,
  `memory_start`/`memory_end`, `memory_access_size`, `bit_width`) on the
  testbench's RAM. With the D-cache off a load sees a fault in data from
  the next cycle, as on QEMU; a fault in code waits for its I-cache line to
  be filled again.
- `fault: cache_l1i` and `cache_l1d` take gem5's `cache_lines`: `valid`
  (the default) draws over the lines the golden's cache trace says are
  valid at the fault's cycle, `all` over the whole data array. The row
  names the word of the array (`...ram0.mem[11]`) and its bit, and
  `faultlist.csv` replays it. The D-cache is off (start.S), so every
  `cache_l1d` fault is masked: HFIM warns, and refuses `valid`. QEMU has
  no cache model: an I-cache fault has no QEMU replay, and a fault in code
  in the RAM acts on QEMU at once but here only when its line is filled
  again.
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
