; =============================================================================
; File    : programs/p5_main.asm
; Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
; Author  : Vu Quoc Anh (SE203519)
; Job     : Firmware of the P5 SoC (assembled into src/prog_rom.v for the chip
;           and fpga/firmware.mem for the PYNQ-Z2 program RAM).
;   1. Fills a line buffer in RAM with "P5 OK!\r\n" (or "P5 ER!" if the ID
;      register of the Timer/ADC block does not read 0xA8) and sets up
;      the timer (PWM 25 %), the ADC (started by every timer overflow) and the
;      interrupts, then prints the line.
;   2. Interrupt service routine (vector 0x10), short on purpose:
;        UART byte received -> becomes the PWM compare value (duty = byte/256)
;        ADC FIFO not empty -> pop one result, show it on gpio_out, and post
;                              {code, channel} in a RAM mailbox
;        TX line pending    -> one character per "THR empty" interrupt, so
;                              the CPU never waits for the UART (it sleeps)
;   3. Main loop: sleeps with WFI until the mailbox is full, then
;        reads the switches (gpio_in[1:0] = ADC channel for the next samples),
;        BTN0 (gpio_in[4]) reads the unmapped address 0x80   -> DECERR demo,
;        BTN1 (gpio_in[5]) writes the read-only GPIO IN      -> SLVERR demo,
;        sends "A<ch>=<code>\r\n" in decimal, but only when the channel
;        changed or the code moved by 2 or more (report on change, +-1 LSB
;        dead band), so a steady input gives one line and not a flood.
;        If the previous line is still being sent, the report waits for the
;        next sample (LAST_* not updated: nothing is lost, only delayed).
; Register convention (there is no hardware save of registers on interrupt):
;   r0..r4 belong to the main program, r5..r7 belong to the ISR only.
; RAM (axil_ram, 16 bytes): 0 MBOX_FLAG  1 MBOX_CODE  2 MBOX_CH
;                           4 LAST_CODE  5 LAST_CH  6 TX_PTR (0 = idle)
;                           8..15 line buffer
; =============================================================================

; ---------------- memory map (8-bit CPU address) ----------------
.equ MBOX_FLAG  0x00
.equ MBOX_CODE  0x01
.equ MBOX_CH    0x02
.equ LAST_CODE  0x04
.equ LAST_CH    0x05
.equ TX_PTR     0x06
.equ LINE       0x08
.equ TMR_CTRL   0x10
.equ TMR_PRESC  0x11
.equ TMR_LOAD   0x12
.equ TMR_CMP    0x13
.equ ADC_CTRL   0x15
.equ ADC_SMP    0x16
.equ ADC_DIV    0x17
.equ ADC_DATA   0x1A
.equ ADC_RCH    0x1B
.equ TADC_IRQEN 0x1D
.equ TADC_ID    0x1F
.equ HOLE       0x80
.equ GPIO_OUT   0xE0
.equ GPIO_IN    0xE4
.equ UART_TX    0xF0
.equ UART_STAT  0xF4
.equ UART_RX    0xF8
.equ UART_IRQEN 0xFC

; ---------------- reset vector ----------------
.org 0x00
        JMP  start

; ---------------- interrupt vector: ISR uses r5, r6, r7 only ----------------
.org 0x10
isr:    LDI  r7, UART_STAT
        LD   r6, [r7]
        LDI  r5, 2
        AND  r6, r6, r5         ; RX_VALID ?
        BZ   isr_adc
        LDI  r7, UART_RX
        LD   r6, [r7]           ; the byte (this read clears RX_VALID)
        LDI  r7, TMR_CMP
        ST   r6, [r7]           ; new PWM duty = byte / 256
isr_adc:
        LDI  r7, ADC_RCH
        LD   r6, [r7]           ; [7] = FIFO has data, [1:0] = channel of the head
        LDI  r5, 0x80
        AND  r5, r5, r6
        BZ   isr_tx             ; FIFO empty
        LDI  r5, 3
        AND  r6, r6, r5
        LDI  r7, MBOX_CH
        ST   r6, [r7]           ; mailbox channel
        LDI  r7, ADC_DATA
        LD   r6, [r7]           ; pop the result (exactly one pop per LD)
        LDI  r7, MBOX_CODE
        ST   r6, [r7]           ; mailbox code
        LDI  r7, GPIO_OUT
        ST   r6, [r7]           ; LEDs follow every sample
        LDI  r7, MBOX_FLAG
        LDI  r6, 1
        ST   r6, [r7]           ; mailbox full
isr_tx: LDI  r7, TX_PTR
        LD   r6, [r7]
        OR   r6, r6, r6
        BZ   isr_end            ; no line to send
        LDI  r7, UART_STAT
        LD   r5, [r7]
        LDI  r7, 1
        AND  r5, r5, r7         ; TX_FULL ?
        BNZ  isr_end            ; holding register still full: next time
        LD   r5, [r6]           ; next character of the line buffer
        LDI  r7, UART_TX
        ST   r5, [r7]
        ADDI r6, 1
        LDI  r5, 0x10
        AND  r5, r5, r6         ; pointer reached 16 ?
        BZ   isr_ptr
        LDI  r6, 0              ; line done: TX idle, "THR empty" interrupt off
        LDI  r7, UART_IRQEN
        LDI  r5, 1
        ST   r5, [r7]
isr_ptr:
        LDI  r7, TX_PTR
        ST   r6, [r7]
isr_end:
        RETI

; ---------------- start-up ----------------
start:  LDI  r0, LINE           ; line buffer = "P5 OK!\r\n"
        LDI  r1, 'P'
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, '5'
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, ' '
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, 'O'
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, 'K'
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, '!'
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, 13
        ST   r1, [r0]
        ADDI r0, 1
        LDI  r1, 10
        ST   r1, [r0]
        LDI  r0, TADC_ID        ; bring-up check: is the Timer/ADC block there?
        LD   r1, [r0]
        LDI  r2, 0xA8
        XOR  r1, r1, r2
        BZ   id_ok
        LDI  r0, 11             ; no: the boot line becomes "P5 ER!"
        LDI  r1, 'E'
        ST   r1, [r0]
        LDI  r0, 12
        LDI  r1, 'R'
        ST   r1, [r0]
id_ok:  LDI  r0, MBOX_FLAG      ; variables
        LDI  r1, 0
        ST   r1, [r0]
        LDI  r0, TX_PTR
        ST   r1, [r0]
        LDI  r0, LAST_CODE
        ST   r1, [r0]
        LDI  r0, LAST_CH
        LDI  r1, 0xFF           ; impossible channel: the first sample is printed
        ST   r1, [r0]
        LDI  r0, TMR_PRESC      ; timer: tick every 4 clocks, 256 ticks per period
        LDI  r1, 3
        ST   r1, [r0]
        LDI  r0, TMR_LOAD
        LDI  r1, 255
        ST   r1, [r0]
        LDI  r0, TMR_CMP
        LDI  r1, 64             ; PWM duty 64 / 256 = 25 %
        ST   r1, [r0]
        LDI  r0, TMR_CTRL
        LDI  r1, 1              ; EN
        ST   r1, [r0]
        LDI  r0, ADC_SMP
        LDI  r1, 3              ; sample window 4 ticks
        ST   r1, [r0]
        LDI  r0, ADC_DIV
        LDI  r1, 2              ; 1 tick = 3 clocks (minimum with CMP_SYNC = 1)
        ST   r1, [r0]
        LDI  r0, ADC_CTRL
        LDI  r1, 0x05           ; EN, TRIG_SEL = 1 (timer overflow), CH 0, WM = 1 entry
        ST   r1, [r0]
        LDI  r0, TADC_IRQEN
        LDI  r1, 0x40           ; interrupt on FIFO watermark (level >= 1)
        ST   r1, [r0]
        JMP  tx_go              ; send the boot line, then the main loop

; ---------------- main loop ----------------
; DI, test, WFI, EI: the race free sleep. If the interrupt comes after the
; test, WFI does not sleep (pending irq = NOP) or wakes at once, and EI lets
; the ISR run right after it.
main:   DI
        LDI  r1, MBOX_FLAG
        LD   r0, [r1]
        OR   r0, r0, r0         ; LD writes no flag: set Z from r0
        BNZ  have
        WFI                     ; IE = 0: wake up on irq, do not take it yet
        EI                      ; now the ISR runs
        JMP  main
have:   ST   r1, [r1]           ; r1 = 0: MBOX_FLAG = 0 (still with IE = 0)
        LDI  r1, MBOX_CODE
        LD   r0, [r1]           ; r0 = code
        LDI  r1, MBOX_CH
        LD   r2, [r1]           ; r2 = channel
        EI
        LDI  r1, GPIO_IN        ; switches and buttons
        LD   r3, [r1]
        LDI  r4, 3
        AND  r4, r4, r3         ; SW1:SW0 = channel for the next samples
        SHL  r4, r4
        SHL  r4, r4
        SHL  r4, r4
        SHL  r4, r4
        LDI  r1, 0x05
        OR   r4, r4, r1
        LDI  r1, ADC_CTRL
        ST   r4, [r1]
        LDI  r4, 0x10
        AND  r4, r4, r3
        BZ   no_b0
        LDI  r1, HOLE
        LD   r4, [r1]           ; BTN0: no slave at 0x80 -> DECERR, bus_err = 1
no_b0:  LDI  r4, 0x20
        AND  r4, r4, r3
        BZ   no_b1
        LDI  r1, GPIO_IN
        ST   r4, [r1]           ; BTN1: GPIO IN is read only -> SLVERR, bus_err = 1
no_b1:  LDI  r1, LAST_CH        ; report on change
        LD   r4, [r1]
        XOR  r4, r4, r2
        BNZ  report             ; other channel
        LDI  r1, LAST_CODE
        LD   r4, [r1]
        SUB  r4, r0, r4         ; d = code - last
        BZ   main               ; d = 0
        ADDI r4, -1
        BZ   main               ; d = +1
        ADDI r4, 2
        BZ   main               ; d = -1
report: LDI  r1, TX_PTR         ; previous line still going out?
        LD   r4, [r1]
        OR   r4, r4, r4
        BNZ  main               ; yes: report at the next sample
        LDI  r1, LAST_CODE
        ST   r0, [r1]
        LDI  r1, LAST_CH
        ST   r2, [r1]
        LDI  r1, LINE           ; "A<ch>=" into the line buffer
        LDI  r3, 'A'
        ST   r3, [r1]
        LDI  r1, 9
        ADDI r2, '0'
        ST   r2, [r1]
        LDI  r1, 10
        LDI  r3, '='
        ST   r3, [r1]
        LDI  r1, 0              ; decimal: count r0 down, count r3 r2 r1 up (BCD)
        LDI  r2, 0              ; r1 = ones, r2 = tens, r3 = hundreds
        LDI  r3, 0              ; (no carry branch in the ISA, only equality tests)
        OR   r0, r0, r0
        BZ   cdone
cloop:  ADDI r1, 1
        LDI  r4, 10
        XOR  r4, r4, r1
        BNZ  cnext
        LDI  r1, 0
        ADDI r2, 1
        LDI  r4, 10
        XOR  r4, r4, r2
        BNZ  cnext
        LDI  r2, 0
        ADDI r3, 1
cnext:  ADDI r0, -1
        BNZ  cloop
cdone:  ADDI r3, '0'
        LDI  r4, 11
        ST   r3, [r4]
        ADDI r2, '0'
        LDI  r4, 12
        ST   r2, [r4]
        ADDI r1, '0'
        LDI  r4, 13
        ST   r1, [r4]           ; bytes 14, 15 keep "\r\n" from the boot line

; ---------------- start sending the line buffer (interrupt driven) ----------------
; Critical section: TX_PTR and the UART IRQ_EN change together with IE = 0.
tx_go:  DI
        LDI  r1, TX_PTR
        LDI  r0, LINE
        ST   r0, [r1]
        LDI  r1, UART_IRQEN
        LDI  r0, 3              ; RX_VALID + THR empty
        ST   r0, [r1]
        EI                      ; the first "THR empty" interrupt comes at once
        JMP  main
