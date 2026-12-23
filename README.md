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

- HFIM 1.25.2 or later (the `flop`, `register`, `memory`, `cache_l1i` and
  `cache_l1d` families; it reads the golden's MHCR, draws `cache_l1d` and
  `cache_l1i` over each valid line and cycle alike, and gives the rates
  over every chosen bit; the `valid` results below are 1.25.2's), and
  `riscv64-unknown-elf-gcc` on `PATH` (Debian's `gcc-riscv64-unknown-elf`).
- hfim-sdk 1.6 or later (it builds `--arch riscv64`).
- The simulator package hfim-sim-rtl 0.8.0, which runs openC906 with its
  D-cache on (the devices strongly ordered and not cacheable, the result
  read through the D-cache, its line layout and dirty bits, the golden's
  MHCR), on top of 0.7.0's memories as targets and cache line trace:
  `hfim init` installs it ([Install](#install)). In the docker form it downloads the release's prebuilt
  image; with `HFIM_RUNTIME=native` (as on a Server) it builds Verilator
  and the testbenches on the host, without root (openC906's testbench takes
  about 90 s with 8 jobs once Verilator is built: hfim-sim-rtl 0.8.0,
  local).

## Install

`hfim init` copies this template into a folder of its own and installs
the hfim-sim-rtl and hfim-sdk versions its `hfim.yaml` pins:

```sh
hfim init c906-baremetal-rtl       # copies the template, installs what it pins
cd c906-baremetal-rtl
hfim run campaigns/mmult/flop.yaml
```

With `HFIM_RUNTIME=native` set, `hfim init` installs the native form.
`hfim setup` in the folder checks each pin and installs what is missing.
For a changed testbench or design, a developer installs a checkout of
hfim-sim-rtl instead: `hfim sim install --path <checkout>`.

## Run

```sh
hfim run campaigns/mmult/flop.yaml          # 200 flips over every flip-flop of the core (fault: flop)
hfim run campaigns/mmult/gpr.yaml           # 200 flips in x1..x31 (fault: register)
hfim run campaigns/mmult/memory_bss.yaml    # 200 flips in .bss: A, B and result (fault: memory)
hfim run campaigns/mmult/memory_stack.yaml  # 200 flips in the live stack (section: .stack-live)
hfim run campaigns/mmult/cache_l1i.yaml     # 200 flips in the I-cache's valid lines (fault: cache_l1i)
hfim run campaigns/mmult/cache_l1d.yaml     # 200 flips in the D-cache's valid lines (fault: cache_l1d)
```

`mmult` multiplies two 16x16 integer matrices (the hfim benchmark): its
golden takes 80,749 cycles (59,205 instructions; `fim_init` is fetched at
cycle 10,454) and about 7 s of one core (native, local, hfim-sim-rtl
0.8.0, one run). With the D-cache off (template 0.4.x) it took 108,325
cycles: the window from `fim_init` to `fim_exit` is 70,295 cycles instead
of 98,963, since a load that hits the D-cache does not wait for the bus.
With the package's checkpoints (hfim-sim-rtl 0.4.0 and later) a row starts
from the golden's state before its cycle and a masked fault often stops
early, so the 200 rows of `flop.yaml` take 209 s on four workers
(native, local, load 17 to 19 on 64 cores, hfim-sim-rtl 0.8.0, build and
golden included; a row: mean 2.74 s, median 2.46 s); a row that hangs
runs to the cycle budget, 10x the golden's cycles, about 45 s (native,
local, four workers, mean of the 45 hangs of `gpr.yaml`). The campaigns state `timeout: 600` for that
reason.

## The board

`board.yaml` names `hfim-rtl-c906`: openC906 at commit b0c06eb in its
default configuration, with 64 MiB of RAM at 0x80000000 (the reset vector
is the ELF's entry), the exit device `fim_exit()` writes at 0x100000 and a
UART transmit register at 0x10000000. `startup/riscv64/` is the QEMU
template's, plus the cache setup of a real C906 boot (Sophgo's FSBL and
T-Head's openC906 smart_run, cited in `start.S`): MCOR `0x30013`
invalidates the caches, BHT and BTB, MHCR `0x7F` turns on the I-cache,
the D-cache (write-back with write-allocate; openC906 has no
write-through mode), the return stack, the branch predictor and the BTB,
and MHINT `0x610C` turns on the D-cache and I-cache prefetch and AMR
(stores that stream over consecutive lines go to the bus without
allocating).
A store stays in the D-cache, and hfim-sim-rtl 0.8.0 reads the result
through it, as a load of the core would; `results.txt` names the MHCR the
golden measured (`0x17f` read back). There is no variant with the D-cache off; a program of your own can write MHCR
`0x71` (as template 0.4.x did), and HFIM then warns on `cache_l1d`.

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
  `flop.yaml` (then `register.yaml`) was `target_types: [register]` with
  `target_registers: [all]`; it draws the same faults as `fault: flop` now.
- `fault: memory` takes QEMU's window keys (`section`, `target_symbol`,
  `memory_start`/`memory_end`, `memory_access_size`, `bit_width`) on the
  testbench's RAM. With the D-cache on, a load reads the cache: a fault in
  the RAM acts only when its line is filled again, as a fault in code waits
  for its I-cache line. In `mmult` A and B are in the D-cache before
  `fim_init` and stay there, so their flips in the RAM are masked; most
  stores to result go to the RAM (AMR) and are read from it at the end:
  `memory_bss.yaml` gives 186 masked and 14 SDC, all 14 in result, and
  `memory_stack.yaml` 200 masked. On QEMU, which models no cache, a load
  reads the flip.
- `fault: cache_l1i` and `cache_l1d` take gem5's `cache_lines`: `valid`
  (the default) draws over the lines the golden's cache trace says are
  valid at the fault's cycle, `all` over the whole data array. The row
  names the word of the array (`...ram0.mem[11]`) and its bit, and
  `faultlist.csv` replays it. The D-cache lines of `mmult` are all dirty
  (written by the program), so a flip there stays until a load reads it
  or a store overwrites it: `cache_l1d.yaml` gives 57 masked and 143 SDC (HFIM 1.25.2)
  over 38 lines.
  A program that keeps the D-cache off (MHCR DE 0 over the window) gets a
  warning with the measured MHCR, and `valid` is refused. QEMU has no
  cache model: an I-cache fault has no QEMU replay, and a fault in code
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

## Reading the results

- The results above are of 200 faults. 200 faults is a check of the
  setup, not a measurement to publish: at a rate near 50% the interval is
  about +/-7 points. `hfim sampling plan --margin` gives the number of
  faults for the margin you need (HFIM's
  [Statistical sampling](https://github.com/HI-REST/hfim/blob/main/docs/manual/statistical-sampling.md#planning-a-campaign)).
- `fault: flop` with `target_elements: [all]` (`flop.yaml`) covers the
  flip-flops only, not the SRAMs: 30,128 flip-flop bits against 585,566
  memory bits (the caches, BHT, JTLB), so `all` is about 5% of the state
  bits. The caches are `cache_l1i` and `cache_l1d` (`cache_l1i.yaml`,
  `cache_l1d.yaml`).
- `memory_stack.yaml` (`section: .stack-live`) gives 200 of 200 masked.
  `main()` keeps only a few words on the stack and calls `fim_exit()`
  without returning, so the registers it saved are never loaded again. This
  is not a bug, but it says nothing about a program that returns.
