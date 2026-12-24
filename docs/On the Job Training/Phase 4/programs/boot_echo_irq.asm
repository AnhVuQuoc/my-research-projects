; =============================================================================
; boot_echo_irq.asm: Phase 4 firmware for risc8_uart_top (interrupt version)
; Author : Vu Quoc Anh (SE203519)
; -----------------------------------------------------------------------------
; Same behavior on the pins as boot_echo.asm, so the course testbench passes:
;   1. Prints "OK!\r\n" (each character from a different instruction),
;      polling STATUS[0] (TX full) before each write.
;   2. Enables the RX interrupt and sleeps (WFI). Each received byte wakes the
;      CPU: the ISR at 0x10 reads RXDATA (this clears RX_VALID, so irq drops),
;      passes the byte through RAM[0] and writes it to TXDATA, then RETI goes
;      back to the WFI loop. Between bytes the CPU fetches nothing.
; Registers: R7 = 0xF0 TXDATA   R6 = 0xF1 STATUS   R5 = 0xF2 RXDATA
;            R3 = 0x01 TX full mask   R0 = 0x00 RAM base
;            R1, R2, R4 = temporaries (the ISR uses R2 and R4 only; main does
;            not use them after EI, and the CPU saves Z / C itself)
; Build    : python3 scripts/asm8.py programs/boot_echo_irq.asm src/prog_rom.v
; =============================================================================

        JMP  main

; ---- interrupt service routine (IRQ_VECTOR = 0x10) ---------------------------
.org 0x10
isr:    LD   R4, [R5]          ; read RX byte (clears RX valid)
        ST   R4, [R0]          ; RAM[0] = byte
        LD   R4, [R0]          ; read it back                 tests LD (RAM)
isr_w:  LD   R2, [R6]          ; THR full?
        AND  R2, R2, R3
        BNZ  isr_w
        ST   R4, [R7]          ; echo it
        RETI                   ; PC <- EPC, IE <- 1, Z / C restored

; ---- main ---------------------------------------------------------------------
.org 0x20
main:   LDI  R7, 0xF0          ; TXDATA address
        LDI  R6, 0xF1          ; STATUS address
        LDI  R5, 0xF2          ; RXDATA address
        LDI  R0, 0x00          ; RAM base
        LDI  R3, 0x00
        ADDI R3, 0x01          ; R3 = 1 (TX full mask)        tests ADDI

; ---- 'O' = 0x27 + 0x28 = 0x4F                               tests ADD
        LDI  R1, 0x27
        LDI  R2, 0x28
        ADD  R4, R1, R2
wait1:  LD   R2, [R6]
        AND  R2, R2, R3
        BNZ  wait1
        ST   R4, [R7]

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

; ---- enable the RX interrupt, then sleep ------------------------------------
        LDI  R1, 0x01
        SHL  R1, R1            ; R1 = 0x02                    tests SHL
        SHR  R1, R1            ; R1 = 0x01 = IRQ_EN.RX
        LDI  R2, 0xF3          ; IRQ_EN address
        ST   R1, [R2]
        EI
sleep:  WFI                    ; wait for a byte
        JMP  sleep             ;                              tests JMP
