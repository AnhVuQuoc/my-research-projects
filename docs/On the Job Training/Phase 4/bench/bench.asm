; =============================================================================
; bench.asm: CPI benchmark for the Phase 3 / P4 pipeline
; Author : Vu Quoc Anh (SE203519)
; 20 software multiplies (shift and add, i * 13 for i = 20..1), then store 16
; bytes (7, 10, 13, ...) and sum them back. Expected: R6 = 170, R4 = 216.
; =============================================================================
        LDI  R0, 0
        LDI  R7, 20
        LDI  R6, 0
outer:  ADD  R2, R7, R0
        LDI  R1, 13
        LDI  R3, 0
        LDI  R5, 1
mloop:  AND  R4, R2, R5
        BZ   skip
        ADD  R3, R3, R1
skip:   SHL  R1, R1
        SHL  R5, R5
        BNZ  mloop
        ADD  R6, R6, R3
        ADDI R7, 0xFF
        BNZ  outer
        LDI  R1, 0
        LDI  R2, 16
        LDI  R3, 7
st:     ST   R3, [R1]
        ADDI R3, 3
        ADDI R1, 1
        ADDI R2, 0xFF
        BNZ  st
        LDI  R1, 0
        LDI  R2, 16
        LDI  R4, 0
ld:     LD   R3, [R1]
        ADD  R4, R4, R3
        ADDI R1, 1
        ADDI R2, 0xFF
        BNZ  ld
        HLT
