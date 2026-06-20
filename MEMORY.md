# 🧠 MEMORY.md — Long-Term Memory

## Project: Smart Home Automation Controller on FPGA

### Distilled Learnings & Decisions
- **Unified Clock Domain Strategy**: Opted for a clock-enable design pattern (`clk_en.v` pulsing at 1 kHz and 10 Hz) rather than physical clock division to avoid multi-clock timing complications and CDC issues.
- **Robust IO Synchronization**: Enforced 2-FF synchronization followed by sequential debouncing counters for all raw button inputs and sensor signals (`debounce.v`) to resolve potential metastability from asynchronous external inputs.
- **Hardware-Only Alarm Path**: Designed the FSM (`ctrl_fsm.v`) to route overcurrent detection directly to state registers that immediately cut off relays (`relays <= 4'b0000`) and set lights to full brightness (`255`) on the next clock edge.
- **Oversampled UART Bridge**: Implemented a 16x oversampling UART receiver (`uart_rx.v`) operating at 115200 baud to connect ESP32/IoT elements reliably.
- **Combinational ROM for Scenes**: Structured the 8 smart home scenes (`scenes.v`) as a clocked lookup table which synthesizes efficiently as distributed LUT RAM on Artix-7/Nexys A7 FPGAs.

### File Manifest & Paths
All deliverables are successfully integrated into the project directory on the Desktop:
1. `rtl/clk_en.v` - Clock enables (1 kHz, 10 Hz)
2. `rtl/debounce.v` - Metastability sync + contact debounce
3. `rtl/pwm8.v` - 8-bit PWM channels for lights and fans
4. `rtl/scenes.v` - Scene configuration ROM
5. `rtl/ctrl_fsm.v` - Mode priority control (ALARM > MAN > AUTO > SCHED)
6. `rtl/uart_rx.v` - 115200 8N1 UART receiver
7. `rtl/proto.v` - Command parser with XOR checksum checking
8. `rtl/top.v` - Top-level structural integration
9. `tb/home_tb.v` - 8-test self-checking simulation testbench
10. `constraints/nexys_a7.xdc` - Pin constraints for Nexys A7 FPGA
11. `scripts/synth.ys` - Yosys synthesis execution script
12. `simulation/eda_playground_single.v` - Integrated flat testbench/RTL file for edaplayground.com
13. `docs/project_report.md` - Complete academic design report
14. `docs/interview_cheatsheet.md` - Academic interview Q&A cheatsheet
15. `README.md` - Complete GitHub-ready repository README
16. `.gitignore` - Project exclusions
17. `build/.gitkeep` - Version track build output directory
