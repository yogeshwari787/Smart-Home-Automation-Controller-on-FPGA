## ============================================================
## nexys_a7.xdc -- XDC Constraints for Nexys A7 / Nexys 4 DDR
## Smart Home Automation Controller
## Author: Student
## Date: 2026-06-20
## ============================================================

## --- System Clock (100 MHz onboard) ---
## Pin W5 is the system clock on Basys3, and W5 or E3 is clock on Nexys
set_property PACKAGE_PIN W5  [get_ports clk_50m]
set_property IOSTANDARD LVCMOS33 [get_ports clk_50m]
create_clock -add -name sys_clk_pin -period 20.00 -waveform {0 10} [get_ports clk_50m]

## --- CPU Reset Button (active HIGH) ---
set_property PACKAGE_PIN C12 [get_ports rst_btn]
set_property IOSTANDARD LVCMOS33 [get_ports rst_btn]
set_property PULLUP true [get_ports rst_btn]

## --- Pushbuttons (4 directional buttons for wall switches) ---
## BTNU = btn0 (toggle L0)
set_property PACKAGE_PIN T18 [get_ports btn0_raw]
set_property IOSTANDARD LVCMOS33 [get_ports btn0_raw]
set_property PULLUP true [get_ports btn0_raw]

## BTNL = btn1 (toggle L1)
set_property PACKAGE_PIN W19 [get_ports btn1_raw]
set_property IOSTANDARD LVCMOS33 [get_ports btn1_raw]
set_property PULLUP true [get_ports btn1_raw]

## BTNR = btn2 (toggle fan F0)
set_property PACKAGE_PIN T17 [get_ports btn2_raw]
set_property IOSTANDARD LVCMOS33 [get_ports btn2_raw]
set_property PULLUP true [get_ports btn2_raw]

## BTND = btn3 (toggle relay R0)
set_property PACKAGE_PIN U17 [get_ports btn3_raw]
set_property IOSTANDARD LVCMOS33 [get_ports btn3_raw]
set_property PULLUP true [get_ports btn3_raw]

## --- Slide Switches for Sensors ---
## SW0 = pir_raw (PIR motion sensor)
set_property PACKAGE_PIN V17 [get_ports pir_raw]
set_property IOSTANDARD LVCMOS33 [get_ports pir_raw]

## SW1 = ldr_dark_raw (LDR: 1=dark environment)
set_property PACKAGE_PIN V16 [get_ports ldr_dark_raw]
set_property IOSTANDARD LVCMOS33 [get_ports ldr_dark_raw]

## SW2 = overcur_raw (Over-current fault: 1=fault)
set_property PACKAGE_PIN W16 [get_ports overcur_raw]
set_property IOSTANDARD LVCMOS33 [get_ports overcur_raw]

## --- PWM Outputs on JA Header (lights and fans) ---
## JA1 = L0_PWM (Light channel 0)
set_property PACKAGE_PIN J1 [get_ports L0_PWM]
set_property IOSTANDARD LVCMOS33 [get_ports L0_PWM]

## JA2 = L1_PWM (Light channel 1)
set_property PACKAGE_PIN L2 [get_ports L1_PWM]
set_property IOSTANDARD LVCMOS33 [get_ports L1_PWM]

## JA3 = L2_PWM (Light channel 2)
set_property PACKAGE_PIN J2 [get_ports L2_PWM]
set_property IOSTANDARD LVCMOS33 [get_ports L2_PWM]

## JA4 = L3_PWM (Light channel 3)
set_property PACKAGE_PIN G2 [get_ports L3_PWM]
set_property IOSTANDARD LVCMOS33 [get_ports L3_PWM]

## JA5 = F0_PWM (Fan channel 0)
set_property PACKAGE_PIN H1 [get_ports F0_PWM]
set_property IOSTANDARD LVCMOS33 [get_ports F0_PWM]

## JA6 = F1_PWM (Fan channel 1)
set_property PACKAGE_PIN K2 [get_ports F1_PWM]
set_property IOSTANDARD LVCMOS33 [get_ports F1_PWM]

## --- Relay Outputs on On-Board LEDs (LED0-LED3) ---
## LED0 = R0 (Relay socket 0)
set_property PACKAGE_PIN U16 [get_ports R0]
set_property IOSTANDARD LVCMOS33 [get_ports R0]

## LED1 = R1 (Relay socket 1)
set_property PACKAGE_PIN E19 [get_ports R1]
set_property IOSTANDARD LVCMOS33 [get_ports R1]

## LED2 = R2 (Relay socket 2)
set_property PACKAGE_PIN U19 [get_ports R2]
set_property IOSTANDARD LVCMOS33 [get_ports R2]

## LED3 = R3 (Relay socket 3)
set_property PACKAGE_PIN V19 [get_ports R3]
set_property IOSTANDARD LVCMOS33 [get_ports R3]

## --- Status LEDs ---
## LED13 = MODE_LED[0] (FSM state bit 0)
set_property PACKAGE_PIN U14 [get_ports {MODE_LED[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {MODE_LED[0]}]

## LED14 = MODE_LED[1] (FSM state bit 1)
set_property PACKAGE_PIN T16 [get_ports {MODE_LED[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {MODE_LED[1]}]

## LED15 = ALARM_LED (Over-current alarm indicator)
set_property PACKAGE_PIN V14 [get_ports ALARM_LED]
set_property IOSTANDARD LVCMOS33 [get_ports ALARM_LED]

## --- UART (USB-UART Bridge on Nexys A7) ---
## RX: PC sends to FPGA
set_property PACKAGE_PIN B18 [get_ports uart_rx_pin]
set_property IOSTANDARD LVCMOS33 [get_ports uart_rx_pin]

## TX: FPGA sends to PC (tied HIGH in RTL, placeholder)
set_property PACKAGE_PIN A18 [get_ports uart_tx]
set_property IOSTANDARD LVCMOS33 [get_ports uart_tx]
