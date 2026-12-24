# =============================================================================
# File    : fpga/pynq_z2.xdc
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Pins of the block design ports on the PYNQ-Z2 (xc7z020clg400-1),
#           from the TUL PYNQ-Z2 master XDC. The clock is FCLK_CLK0 from the
#           PS (100 MHz), constrained by the block design itself, so there is
#           no create_clock here and the ASIC SDC is not used.
# =============================================================================

## Switches SW0, SW1 -> gpio_in[1:0] (ADC channel)
set_property -dict { PACKAGE_PIN M20 IOSTANDARD LVCMOS33 } [get_ports { sw[0] }]
set_property -dict { PACKAGE_PIN M19 IOSTANDARD LVCMOS33 } [get_ports { sw[1] }]

## Buttons BTN0..3: BTN0 -> DECERR demo, BTN1 -> SLVERR demo, BTN3 -> SoC reset
set_property -dict { PACKAGE_PIN D19 IOSTANDARD LVCMOS33 } [get_ports { btn[0] }]
set_property -dict { PACKAGE_PIN D20 IOSTANDARD LVCMOS33 } [get_ports { btn[1] }]
set_property -dict { PACKAGE_PIN L20 IOSTANDARD LVCMOS33 } [get_ports { btn[2] }]
set_property -dict { PACKAGE_PIN L19 IOSTANDARD LVCMOS33 } [get_ports { btn[3] }]

## LEDs LD0..LD3 = ADC code bits 4..7 (gpio_out[7:4])
set_property -dict { PACKAGE_PIN R14 IOSTANDARD LVCMOS33 } [get_ports { led[0] }]
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports { led[1] }]
set_property -dict { PACKAGE_PIN N16 IOSTANDARD LVCMOS33 } [get_ports { led[2] }]
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports { led[3] }]

## RGB LED LD4 (blue = PWM) and LD5 (red = bus_err, green = heartbeat, blue = irq)
set_property -dict { PACKAGE_PIN L15 IOSTANDARD LVCMOS33 } [get_ports { led4_b }]
set_property -dict { PACKAGE_PIN G17 IOSTANDARD LVCMOS33 } [get_ports { led4_g }]
set_property -dict { PACKAGE_PIN N15 IOSTANDARD LVCMOS33 } [get_ports { led4_r }]
set_property -dict { PACKAGE_PIN G14 IOSTANDARD LVCMOS33 } [get_ports { led5_b }]
set_property -dict { PACKAGE_PIN L14 IOSTANDARD LVCMOS33 } [get_ports { led5_g }]
set_property -dict { PACKAGE_PIN M15 IOSTANDARD LVCMOS33 } [get_ports { led5_r }]

## PMOD JA (top row): JA1 SoC TX, JA2 SoC RX, JA3 PWM, JA4 ADC sample
set_property -dict { PACKAGE_PIN Y18 IOSTANDARD LVCMOS33 } [get_ports { ja_uart_tx }]
set_property -dict { PACKAGE_PIN Y19 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { ja_uart_rx }]
set_property -dict { PACKAGE_PIN Y16 IOSTANDARD LVCMOS33 } [get_ports { ja_pwm }]
set_property -dict { PACKAGE_PIN Y17 IOSTANDARD LVCMOS33 } [get_ports { ja_sample }]

## Buttons, switches and the PMOD RX line are asynchronous; each goes through
## a 2 flip-flop synchronizer inside the SoC or reset_sync, so no timing paths
## from these pins are checked.
set_false_path -from [get_ports { sw[*] btn[*] ja_uart_rx }]

## Rev 2 (P5 review): outputs to LEDs and PMOD have no timing requirement on
## the board (LEDs, a scope, a UART at 115200 baud): say so, instead of
## leaving them unconstrained (Vivado methodology check TIMING-18).
set_false_path -to [get_ports { led[*] led4_* led5_* ja_uart_tx ja_pwm ja_sample }]
