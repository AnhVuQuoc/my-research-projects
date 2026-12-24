; =============================================================================
; File    : programs/led_count.asm
; Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
; Author  : Vu Quoc Anh (SE203519)
; Job     : Smallest program for the PYNQ-Z2 loader test: counts on GPIO OUT
;           (LD3..0 show bits 7..4) with a delay loop, no interrupts.
;           Loaded from Python (P5SoC.load_asm) or by tb_pynq_core.
; =============================================================================
        LDI  r0, 0xE0           ; GPIO OUT
        LDI  r1, 0              ; counter
loop:   ADDI r1, 1
        ST   r1, [r0]           ; one AXI -> APB write per count
        LDI  r2, 0              ; delay: 256 x inner loop
d1:     ADDI r2, 1
        BNZ  d1
        JMP  loop
