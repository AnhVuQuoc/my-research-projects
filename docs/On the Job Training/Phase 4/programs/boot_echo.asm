; =============================================================================
; boot_echo.asm: Phase 4 firmware for risc8_uart_top (polling version)
; Author : Vu Quoc Anh (SE203519)
; -----------------------------------------------------------------------------
; Same behavior as the course boot_echo.asm, rewritten for the Phase 3 ISA
; (branches test the Z flag: BZ jumps if Z = 1, BNZ jumps if Z = 0).
;   1. Prints "OK!\r\n". Each character is computed with a different
;      instruction, so the message only appears if the ALU works.
;   2. Echoes every byte received on UART RX back on UART TX, passing it
;      through RAM[0] (tests LD and ST to RAM).
; Registers: R7 = 0xF0 TXDATA   R6 = 0xF1 STATUS   R5 = 0xF2 RXDATA
;            R3 = 0x01 TX busy mask   R0 = 0x00 RAM base
;            R1, R2, R4 = temporaries
; Build    : python3 scripts/asm8.py programs/boot_echo.asm src/prog_rom.v
; =============================================================================

        LDI  R7, 0xF0          ; TXDATA address
        LDI  R6, 0xF1          ; STATUS address
        LDI  R5, 0xF2          ; RXDATA address
        LDI  R0, 0x00          ; RAM base (R0 is a normal register here)
        LDI  R3, 0x00
        ADDI R3, 0x01          ; R3 = 1 (TX busy mask)       tests ADDI

; ---- 'O' = 0x27 + 0x28 = 0x4F                               tests ADD
        LDI  R1, 0x27
        LDI  R2, 0x28
        ADD  R4, R1, R2
wait1:  LD   R2, [R6]          ; read STATUS
        AND  R2, R2, R3        ; keep TX busy, sets Z         tests AND
        BNZ  wait1             ; busy: wait                   tests BNZ
        ST   R4, [R7]          ; send                         tests ST

; ---- 'K' = 0x50 - 0x05 = 0x4B                               tests SUB
        LDI  R1, 0x50
        LDI  R2, 0x05
        SUB  R4, R1, R2
wait2:  LD   R2, [R6]
        AND  R2, R2, R3
        BNZ  wait2
        ST   R4, [R7]

; ---- '!' = 0x42 >> 1 = 0x21                                 tests SHR
        LDI  R1, 0x42
        SHR  R4, R1
wait3:  LD   R2, [R6]
        AND  R2, R2, R3
        BNZ  wait3
        ST   R4, [R7]

; ---- '\r' = 0x08 | 0x05 = 0x0D                              tests OR
        LDI  R1, 0x08
        LDI  R2, 0x05
        OR   R4, R1, R2
wait4:  LD   R2, [R6]
        AND  R2, R2, R3
        BNZ  wait4
        ST   R4, [R7]

; ---- '\n' = 0x0F ^ 0x05 = 0x0A                              tests XOR
        LDI  R1, 0x0F
        LDI  R2, 0x05
        XOR  R4, R1, R2
wait5:  LD   R2, [R6]
        AND  R2, R2, R3
        BNZ  wait5
        ST   R4, [R7]

; ---- echo loop -----------------------------------------------------------------
echo:   LDI  R1, 0x01
        SHL  R1, R1            ; R1 = 0x02 (RX valid mask)    tests SHL
        LD   R2, [R6]          ; read STATUS
        AND  R2, R2, R1
        BZ   echo              ; nothing received: wait       tests BZ
        LD   R4, [R5]          ; read RX byte (clears RX valid)
        ST   R4, [R0]          ; RAM[0] = byte
        LD   R4, [R0]          ; read it back from RAM        tests LD (RAM)
wait6:  LD   R2, [R6]
        AND  R2, R2, R3
        BNZ  wait6
        ST   R4, [R7]          ; echo it
        JMP  echo              ;                              tests JMP
