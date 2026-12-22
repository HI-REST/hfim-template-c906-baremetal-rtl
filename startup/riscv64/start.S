/* SPDX-FileCopyrightText: 2026 HI-REST and the HFIM contributors */
/* SPDX-License-Identifier: MIT */

/* Minimal RISC-V startup for the openC906 RTL board (QEMU virt map), caches on */
.section .text.start
.global _start
_start:
    /* Enable FPU: set mstatus.FS = 11 (Dirty) */
    li t0, (3 << 13)
    csrs mstatus, t0

    /* The C906 cache setup of a real boot, in its order: Sophgo's FSBL
       (sophgo/fsbl 5a80c12, lib/cpu/riscv/bl1_entrypoint.S:78-85) and
       T-Head's openC906 smart_run (XUANTIE-RV/openc906 b0c06eb,
       smart_run/tests/lib/crt0.s:124-136) write MCOR, MHCR, then MHINT.
       QEMU's c906fdv takes the writes and models no cache, so the same
       ELF runs on both. */

    /* MCOR 0x30013: invalidate the I-cache and the D-cache (SEL 3, INV),
       the BHT and the BTB before they are turned on. openC906 already
       invalidates them out of reset (cp0/rtl/aq_cp0_rst_ctrl.v:253-269),
       so here it moves the cycles and the lines the caches fill (mmult
       without MHINT: with MCOR, fim_init at 10,738 instead of 9,699, 51
       D-cache lines instead of 49, 7 I-cache lines instead of 6). */
    li t0, 0x30013
    csrs 0x7c2, t0

    /* MHCR 0x7F: I-cache, D-cache (write-allocate, write-back), return
       stack, branch predictor and BTB on (IE|DE|WA|WB|RS|BPE|BTB). WB is
       the constant 1 in openC906 (cp0/rtl/aq_cp0_ext_csr.v:694): there
       is no write-through mode. A store stays in the D-cache, and the
       testbench reads the result through it (hfim-sim-rtl 0.8.0). */
    li t0, 0x7f
    csrs 0x7c1, t0

    /* MHINT 0x610C: D-cache prefetch (DPLD, bit 2) with distance 3 (bits
       14:13), AMR 1 (bits 4:3: no write-allocate once stores stream over
       consecutive lines) and I-cache prefetch of the next line (IPLD,
       bit 8). Each is a flip-flop of openC906
       (cp0/rtl/aq_cp0_ext_csr.v:854-883) that drives the LSU
       (lsu/rtl/aq_lsu_pfb_top.v:255-286, lsu/rtl/aq_lsu_amr.v:142) or the
       IFU (ifu/rtl/aq_ifu_icache.v:1042). */
    li t0, 0x610c
    csrs 0x7c5, t0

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
