; =============================================================================
; File    : programs/p5_systest.asm
; Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2), Rev 2
; Author  : Vu Quoc Anh (SE203519)
; Job     : System test of the Rev 2 blocks, run by the CPU itself
;           (tb/tb_systest.v loads it into a program RAM):
;   1. interrupt controller: only DMA done (bit 3) and bus error (bit 2) on
;   2. DMA copies RAM 0..3 -> RAM 4..7 while the CPU sleeps in WFI; the CPU
;      wakes up on the DMA done interrupt (its clock is gated meanwhile)
;   3. the copy is checked byte by byte
;   4. a read of the hole 0x80 gives DECERR; the bus error interrupt makes
;      the ISR save ERR_ADDR and ERR_INFO, then clear the capture (W1C)
;   5. ERR_ADDR must be 0x80 and ERR_INFO 0x83 (VALID, read, CPU, DECERR)
;   6. pass: gpio_out = 0xA5, then HLT (the CPU clock stops for good)
;      fail: gpio_out = 0xE0 + step number, then HLT
; Registers: r0..r4 main program, r5..r7 ISR only (no hardware save).
; RAM: 0..3 source, 4..7 copy, 13 SAVE_INFO, 14 SAVE_ADDR, 15 FLAG_DMA
; =============================================================================
.equ SAVE_INFO  0x0D
.equ SAVE_ADDR  0x0E
.equ FLAG_DMA   0x0F
.equ HOLE       0x80
.equ DMA_SRC    0xC0
.equ DMA_DST    0xC4
.equ DMA_LEN    0xC8
.equ DMA_CTRL   0xCC
.equ IRQ_STAT   0xD0
.equ IRQ_EN     0xD4
.equ ERR_INFO   0xD8
.equ ERR_ADDR   0xDC
.equ GPIO_OUT   0xE0

.org 0x00
        JMP  start

; ---------------- interrupt service routine ----------------
.org 0x10
isr:    LDI  r7, IRQ_STAT
        LD   r6, [r7]           ; [7:4] pending, [3:0] sources
        LDI  r5, 0x80
        AND  r5, r5, r6         ; DMA done pending ?
        BZ   isr_err
        LDI  r7, DMA_CTRL
        LDI  r5, 0x10
        ST   r5, [r7]           ; CLEAR: DONE = 0, the request goes away
        LDI  r7, FLAG_DMA
        LDI  r5, 1
        ST   r5, [r7]
isr_err:
        LDI  r5, 0x40
        AND  r5, r5, r6         ; bus error pending ?
        BZ   isr_end
        LDI  r7, ERR_ADDR
        LD   r5, [r7]
        LDI  r7, SAVE_ADDR
        ST   r5, [r7]
        LDI  r7, ERR_INFO
        LD   r5, [r7]
        LDI  r7, SAVE_INFO
        ST   r5, [r7]
        LDI  r7, ERR_INFO
        LDI  r5, 0x80
        ST   r5, [r7]           ; write 1 to clear the capture
isr_end:
        RETI

; ---------------- main ----------------
start:  LDI  r1, 0              ; the RAM has no reset: clear the flags first
        LDI  r0, SAVE_INFO
        ST   r1, [r0]
        LDI  r0, SAVE_ADDR
        ST   r1, [r0]
        LDI  r0, FLAG_DMA
        ST   r1, [r0]
        LDI  r0, 0              ; source pattern 11 22 33 44 in RAM 0..3
        LDI  r1, 0x11
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, 0x22
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, 0x33
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, 0x44
        ST   r1, [r0]
        LDI  r0, IRQ_EN         ; step 1: DMA done and bus error only
        LDI  r1, 0x0C
        ST   r1, [r0]
        LDI  r0, DMA_SRC        ; step 2: DMA 0..3 -> 4..7
        LDI  r1, 0
        ST   r1, [r0]
        LDI  r0, DMA_DST
        LDI  r1, 4
        ST   r1, [r0]
        LDI  r0, DMA_LEN
        LDI  r1, 4
        ST   r1, [r0]
        EI
        LDI  r0, DMA_CTRL
        LDI  r1, 0x0F           ; START, SRC_INC, DST_INC, IRQ_EN
        ST   r1, [r0]
wait1:  WFI                     ; sleep until the DMA is done
        LDI  r0, FLAG_DMA
        LD   r1, [r0]
        OR   r1, r1, r1
        BZ   wait1
        LDI  r4, 0xE3           ; step 3: check the copy
        LDI  r0, 4
        LD   r1, [r0]
        LDI  r2, 0x11
        SUB  r3, r1, r2
        BNZ  fail
        ADDI r0, 1
        LD   r1, [r0]
        LDI  r2, 0x22
        SUB  r3, r1, r2
        BNZ  fail
        ADDI r0, 1
        LD   r1, [r0]
        LDI  r2, 0x33
        SUB  r3, r1, r2
        BNZ  fail
        ADDI r0, 1
        LD   r1, [r0]
        LDI  r2, 0x44
        SUB  r3, r1, r2
        BNZ  fail
        LDI  r4, 0xE4           ; step 4: bus error
        LDI  r0, HOLE
        LD   r1, [r0]           ; DECERR, data 0
wait2:  LDI  r0, SAVE_ADDR
        LD   r1, [r0]
        OR   r1, r1, r1
        BZ   wait2              ; the ISR has not run yet
        LDI  r4, 0xE5           ; step 5: what the capture said
        LDI  r2, HOLE
        SUB  r3, r1, r2
        BNZ  fail
        LDI  r0, SAVE_INFO
        LD   r1, [r0]
        LDI  r2, 0x83
        SUB  r3, r1, r2
        BNZ  fail
        LDI  r0, ERR_INFO       ; the capture was cleared
        LD   r1, [r0]
        OR   r1, r1, r1
        BNZ  fail
        LDI  r0, GPIO_OUT       ; step 6: pass
        LDI  r1, 0xA5
        ST   r1, [r0]
        HLT
fail:   LDI  r0, GPIO_OUT
        ST   r4, [r0]
        HLT
