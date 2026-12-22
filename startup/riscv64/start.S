/* SPDX-FileCopyrightText: 2026 HI-REST and the HFIM contributors */
/* SPDX-License-Identifier: MIT */

/* Minimal RISC-V startup for the openC906 RTL board (QEMU virt map), caches on */
.section .text.start
.global _start
_start:
    /* Enable FPU: set mstatus.FS = 11 (Dirty) */
    li t0, (3 << 13)
    csrs mstatus, t0

    /* The C906 cache setup of a real boot: Sophgo's FSBL (sophgo/fsbl
       5a80c12, lib/cpu/riscv/bl1_entrypoint.S:78-82) and T-Head's
       openC906 smart_run (XUANTIE-RV/openc906 b0c06eb,
       smart_run/tests/lib/crt0.s:124-129) write MCOR, then MHCR. QEMU's
       c906fdv takes the writes and models no cache, so the same ELF runs
       on both. */

    /* MCOR 0x30013: invalidate the I-cache and the D-cache (SEL 3, INV),
       the BHT and the BTB before they are turned on. openC906 already
       invalidates them out of reset (cp0/rtl/aq_cp0_rst_ctrl.v:253-269),
       so here it only moves fim_init (1,039 cycles later in mmult). */
    li t0, 0x30013
    csrs 0x7c2, t0

    /* MHCR 0x7F: I-cache, D-cache (write-allocate, write-back), return
       stack, branch predictor and BTB on (IE|DE|WA|WB|RS|BPE|BTB). WB is
       the constant 1 in openC906 (cp0/rtl/aq_cp0_ext_csr.v:694): there
       is no write-through mode. A store stays in the D-cache, and the
       testbench reads the result through it (hfim-sim-rtl 0.8.0).
       The same sources then write MHINT 0x610C (D-cache and I-cache
       prefetch, AMR), which openC906 implements
       (cp0/rtl/aq_cp0_ext_csr.v:854-883). It stays at reset here:
       hfim-sim-rtl 0.8.0 checks an I-cache line against the core's
       refills (AXI ID 0), and the I-cache prefetch reads with ID 1
       (ifu/rtl/aq_ifu_icache.v:1362), so that check fails and HFIM
       refuses cache_lines: valid on the I-cache. */
    li t0, 0x7f
    csrs 0x7c1, t0

    /* Zero BSS */
    la t0, __bss_start
    la t1, __bss_end
1:  bgeu t0, t1, 2f
    sd zero, 0(t0)
    addi t0, t0, 8
    j 1b
2:

    la sp, __stack_top
    call main
3:  wfi
    j 3b
