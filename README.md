# Smart Home Automation Controller on FPGA

![Language: Verilog](https://img.shields.io/badge/Language-Verilog-blue)
![Tool: EDA Playground](https://img.shields.io/badge/Tool-EDA%20Playground-green)
![Board: Nexys A7](https://img.shields.io/badge/Board-Nexys%20A7-orange)
![Status: Simulation Ready](https://img.shields.io/badge/Status-Simulation%20Ready-brightgreen)

> A fully parameterizable FPGA-based smart home automation controller with PWM lighting, fan control, relay management, sensor-driven automation, UART/IoT bridge, and hardware safety mechanisms.

---

## Table of Contents
1. [Overview](#overview)
2. [Problem Statement](#problem-statement)
3. [Architecture](#architecture)
4. [FSM State Diagram](#fsm-state-diagram)
5. [Signal Table](#signal-table)
6. [Control Logic Table](#control-logic-table)
7. [Scene Presets](#scene-presets)
8. [UART Protocol](#uart-protocol)
9. [Tech Stack](#tech-stack)
10. [Folder Structure](#folder-structure)
11. [How to Simulate on EDA Playground](#how-to-simulate-on-eda-playground)
12. [Waveform Guide](#waveform-guide)
13. [VLSI Concepts Used](#vlsi-concepts-used)
14. [FPGA Implementation (Vivado)](#fpga-implementation-vivado)
15. [Future Improvements](#future-improvements)
16. [Interview Q&A](#interview-qa)
17. [License](#license)

---

## Overview

This project implements a complete smart home automation controller on an FPGA (Nexys A7 / Artix-7). It manages:

- **Lighting**: 4 channels (L0–L3) with 8-bit PWM dimming
- **Fans**: 2 channels (F0–F1) with 8-bit PWM speed control
- **Relay Sockets**: 4 channels (R0–R3) for switching AC loads
- **Sensors**: PIR (motion), LDR (ambient light), temperature threshold, door sensor, over-current
- **Manual Control**: 4 wall buttons with hardware debounce
- **Scene Presets**: 8 scenes in combinational ROM (Evening, Work, Night, Movie, Morning, Security, Custom)
- **4 Operating Modes**: MANUAL → SENSOR_AUTO → SCHEDULE → ALARM
- **UART Bridge**: 115200-N-8-1 to ESP32/Raspberry Pi for MQTT/IoT control
- **Safety**: Over-current detection forces ALARM state; all relays off

---

## Problem Statement

Traditional home automation uses microcontrollers (Arduino, ESP32) which are software-based and have limitations:
- Single-threaded execution → no true parallel control
- Software debounce wastes CPU cycles
- No hardware safety guarantees (relay cutoff must be in software)
- RTOS required for real-time control → increased complexity

**FPGA advantages** for home automation:
- True parallelism: all PWM channels update simultaneously every clock
- Hardware debounce: implemented in dedicated flip-flop logic
- Deterministic timing: no OS jitter
- Hardware-enforced safety: ALARM state cuts relays in combinational logic, not software
- Scalable: add more channels by changing parameters, not rewriting code

---

## Architecture

```
                          SMART HOME AUTOMATION CONTROLLER
                          ================================

 Sensor/Button Inputs         Control Core              Output Channels
 ─────────────────            ────────────              ───────────────
 PIR_raw ──────►[Debounce]──►|           |──► dutyL0──►[PWM8]──► L0_PWM (Light 0)
 LDR_raw ──────►[Debounce]──►|           |──► dutyL1──►[PWM8]──► L1_PWM (Light 1)
 OVERCUR_raw──►[Debounce]──►|           |──► dutyL2──►[PWM8]──► L2_PWM (Light 2)
                              |           |──► dutyL3──►[PWM8]──► L3_PWM (Light 3)
 btn0_raw ─────►[Debounce]──►|  ctrl_fsm |──► dutyF0──►[PWM8]──► F0_PWM (Fan 0)
 btn1_raw ─────►[Debounce]──►|   (FSM)   |──► dutyF1──►[PWM8]──► F1_PWM (Fan 1)
 btn2_raw ─────►[Debounce]──►|           |──► relays──────────► R0,R1,R2,R3
 btn3_raw ─────►[Debounce]──►|           |──► alarm_active───► ALARM_LED
                              |           |──► mode_out──────► MODE_LED[1:0]
 uart_rx_pin──►[uart_rx]──►  |           |
               [proto]──────►|           |◄── scene_L0..F1,R
                              |           |         ▲
                              └───────────┘    [scenes ROM]
                                    ▲               ▲
                              [clk_en 1kHz]   cmd_scene_idx
                              [clk_en 10Hz]
```

---

## FSM State Diagram

```
                    Reset
                      │
                      ▼
              ┌───────────────┐
    ┌────────►│  S_MANUAL     │◄──────── manual_evt (any btn)
    │         │  (0b00)       │
    │         └───────┬───────┘
    │                 │ cmd_set_scene
    │                 ▼
    │         ┌───────────────┐
    │         │  S_AUTO       │ ← PIR+dark → Evening scene
    │         │  (0b10)       │ ← no PIR 3s → OFF (scene 0)
    │         └───────┬───────┘
    │                 │ sched_set_scene
    │                 ▼
    │         ┌───────────────┐
    │         │  S_SCHED      │ ← Load scene from index
    │         │  (0b01)       │
    │         └───────────────┘
    │                 │
    │           overcur=1 (from any state)
    │                 │
    │                 ▼
    │         ┌───────────────┐
    └─────────│  S_ALARM      │ ← relays=0, lights=255, ALARM_LED=1
  overcur=0   │  (0b11)       │   ONLY exits when overcur clears
              └───────────────┘
```

---

## Signal Table

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `clk_50m` | IN | 1 | 50 MHz system clock (W5 on Nexys A7) |
| `rst_btn` | IN | 1 | Active-HIGH reset (CPU_RESET, C12) |
| `pir_raw` | IN | 1 | PIR motion sensor (SW0) |
| `ldr_dark_raw` | IN | 1 | LDR: 1=dark environment (SW1) |
| `overcur_raw` | IN | 1 | Over-current fault: 1=fault (SW2) |
| `btn0_raw` | IN | 1 | Wall button 0 — toggle L0 (BTNU) |
| `btn1_raw` | IN | 1 | Wall button 1 — toggle L1 (BTNL) |
| `btn2_raw` | IN | 1 | Wall button 2 — toggle F0 (BTNR) |
| `btn3_raw` | IN | 1 | Wall button 3 — toggle R0 (BTND) |
| `uart_rx_pin` | IN | 1 | UART RX from ESP32/USB (B18) |
| `uart_tx` | OUT | 1 | UART TX to host — tied HIGH (A18) |
| `L0_PWM..L3_PWM` | OUT | 1 each | Light channel PWM outputs (JA1-JA4) |
| `F0_PWM, F1_PWM` | OUT | 1 each | Fan channel PWM outputs (JA5-JA6) |
| `R0..R3` | OUT | 1 each | Relay socket outputs (LED0-LED3) |
| `ALARM_LED` | OUT | 1 | Over-current alarm indicator (LED15) |
| `MODE_LED[1:0]` | OUT | 2 | FSM state display (LED13-LED14) |

---

## Control Logic Table

| PIR | Dark | Overcur | Mode | Night | → L0 duty | F0 duty | Relays | Alarm |
|-----|------|---------|------|-------|-----------|---------|--------|-------|
| X | X | 1 | ALARM | X | 255 | 0 | 0000 | 1 |
| 0 | X | 0 | MANUAL | 0 | 0 or 200* | 0 or 150* | R0 toggle | 0 |
| 0 | X | 0 | MANUAL | 1 | 0 or 40** | 0 or 40** | R0 toggle | 0 |
| 1 | 1 | 0 | AUTO | 0 | 40 (Eve.) | 0 | 0001 | 0 |
| 1 | 0 | 0 | AUTO | 0 | 0 | 0 | 0000 | 0 |
| 0 | X | 0 | AUTO | 0 | 0 (idle) | 0 | 0000 | 0 |
| X | X | 0 | SCHED | X | scene_L0 | scene_F0 | scene_R | 0 |

\* Toggle between 0 and 200 (L0), 0 and 150 (F0)
\** Night mode caps any duty above 40 to 40

---

## Scene Presets

| # | Name | L0 | L1 | L2 | L3 | F0 | F1 | Relays |
|---|------|----|----|----|----|----|-----|--------|
| 0 | ALL OFF | 0 | 0 | 0 | 0 | 0 | 0 | 0000 |
| 1 | Evening | 40 | 20 | 10 | 0 | 0 | 0 | 0001 |
| 2 | Work | 200 | 180 | 0 | 0 | 80 | 0 | 0010 |
| 3 | Night | 10 | 0 | 0 | 10 | 0 | 0 | 0000 |
| 4 | Movie | 5 | 0 | 0 | 30 | 40 | 0 | 0100 |
| 5 | Morning | 255 | 200 | 150 | 100 | 120 | 60 | 1111 |
| 6 | Security | 255 | 255 | 255 | 255 | 0 | 0 | 0000 |
| 7 | Custom | 128 | 64 | 32 | 16 | 100 | 50 | 1010 |

---

## UART Protocol

Frame format: `0xAA <CMD> <LEN> <payload...> <XOR_CHK>`

XOR checksum = CMD ⊕ LEN ⊕ payload[0] ⊕ ... ⊕ payload[N]

| CMD | Name | LEN | Payload | Example |
|-----|------|-----|---------|---------|
| 0x01 | SET_DUTY | 2 | [ch(8-bit), duty(8-bit)] | `AA 01 02 00 C8 CB` (L0=200) |
| 0x02 | SET_RELAY | 1 | [mask(4-bit in byte)] | `AA 02 01 05 06` (R0+R2=ON) |
| 0x03 | LOAD_SCENE | 1 | [idx(3-bit in byte)] | `AA 03 01 02 00` (Work scene) |
| 0x04 | SET_NIGHT | 1 | [on(1-bit in byte)] | `AA 04 01 01 04` (enable) |

---

## Tech Stack

| Tool | Purpose |
|------|---------|
| Verilog-2001 | RTL design language (all modules) |
| SystemVerilog | FSM state encoding (ctrl_fsm.v) |
| EDA Playground | Free online simulation (Icarus Verilog 12.0) |
| ModelSim / Vivado Sim | Advanced simulation and debugging |
| Xilinx Vivado 2023.x | Synthesis, P&R for Nexys A7 |
| Yosys | Open-source synthesis (synth.ys) |
| GTKWave / EPWave | Waveform viewer |

---

## Folder Structure

```
Smart-Home-Automation-FPGA/
├── rtl/
│   ├── clk_en.v          # Clock-enable tick generator
│   ├── debounce.v        # 2-FF synchronizer + debounce
│   ├── pwm8.v            # 8-bit PWM generator
│   ├── scenes.v          # Scene preset ROM (8 scenes)
│   ├── ctrl_fsm.v        # Master control FSM
│   ├── uart_rx.v         # UART 8N1 receiver (16x oversample)
│   ├── proto.v           # UART protocol frame parser
│   └── top.v             # Top-level integration
├── tb/
│   └── home_tb.v         # Self-checking testbench
├── constraints/
│   └── nexys_a7.xdc      # Nexys A7 pin constraints
├── simulation/
│   └── eda_playground_single.v  # All-in-one EDA Playground file
├── scripts/
│   └── synth.ys          # Yosys synthesis script
├── docs/
│   ├── project_report.md     # Full academic project report
│   └── interview_cheatsheet.md # Interview Q&A Cheatsheet
├── build/
│   └── .gitkeep          # Holds generated synthesis outputs
├── README.md
└── .gitignore
```

---

## How to Simulate on EDA Playground

### Quick Start (5 minutes):

1. Go to **https://edaplayground.com** → Sign up free (or log in)
2. **Left panel** → Languages & Libraries → Select **Verilog/SystemVerilog**
3. **Simulator** → Select **Icarus Verilog 12.0** (free tier)
4. In the **Testbench** pane (left): paste the entire contents of `simulation/eda_playground_single.v`
5. Leave the **Design** pane empty (all modules are in the testbench file)
6. Check ✅ **"Open EPWave after run"**
7. Click ▶ **Run**

### In EPWave Viewer:
8. Click **"Add Signals"** → expand `home_tb` → expand `dut`
9. Add these signals to view:
   - `clk_50m`, `rst_btn`
   - `pir_raw`, `ldr_dark_raw`, `overcur_raw`
   - `L0_PWM`, `F0_PWM`
   - `R0`, `R1`, `R2`, `R3`
   - `ALARM_LED`, `MODE_LED`
10. Press **Ctrl+A** to zoom to full simulation time
11. Screenshot your waveform → save as `waveforms/sim_waveform.png`

---

## Waveform Guide

| Signal | Expected Behavior |
|--------|-----------------|
| `L0_PWM` | Duty changes after btn0 press (MANUAL); 40/255 duty in AUTO; 255 in ALARM |
| `ALARM_LED` | Goes HIGH when `overcur_raw=1`; returns to LOW when cleared |
| `MODE_LED` | 00=MANUAL, 01=SCHED, 10=AUTO, 11=ALARM — changes with state transitions |
| `R0..R3` | All 0 during ALARM; R0 toggles via btn3; follows scene preset mask in AUTO |
| `F0_PWM` | Toggles to duty=150 after btn2 press; 0 in ALARM; 80 in Work scene |

---

## VLSI Concepts Used

| Concept | Where Used |
|---------|-----------|
| Clock Domain Crossing | 2-FF synchronizer in debounce.v |
| Clock Gating via Enable | clk_en.v: tick-based enable instead of divided clock |
| Finite State Machine | ctrl_fsm.v: 4-state Moore FSM |
| PWM Generation | pwm8.v: 8-bit counter/comparator |
| Parameterized Design | clk_en, debounce, pwm8, uart_rx all use parameters |
| Combinational ROM | scenes.v: case-based lookup table |
| UART Protocol | uart_rx.v: 16x oversampled 8N1 receiver |
| Protocol FSM | proto.v: frame parser with XOR checksum |
| Active-Low Reset | All modules: async reset on negedge rst_n |
| Priority Encoding | ctrl_fsm.v: ALARM > MANUAL > AUTO > SCHED |
| Edge Detection | debounce.v: rise_pulse via level ^ level_prev |
| Synthesis Script | scripts/synth.ys: Yosys flow |

---

## FPGA Implementation (Vivado)

```bash
# 1. Open Vivado 2023.x and create new project
# 2. Add source files:
#    Project → Add Sources → Add RTL files from rtl/
# 3. Add constraints:
#    Project → Add Sources → Add constraints/nexys_a7.xdc
# 4. Set top module: top.v
# 5. Run Synthesis:
#    Flow → Run Synthesis
# 6. Run Implementation:
#    Flow → Run Implementation
# 7. Generate Bitstream:
#    Flow → Generate Bitstream
# 8. Program device:
#    Tools → Open Hardware Manager → Program Device
#    Select .bit file from impl_1/
```

**Expected Utilization:**
- LUTs: ~150–300 (out of 20,800 on Artix-7 XC7A35T)
- FFs: ~100–200
- BRAM: 0 (scene ROM in LUTs due to small size)
- DSPs: 0
- Timing: slack positive at 50 MHz (Fmax ~120+ MHz estimated)

---

## License

MIT License — free to use, modify, and distribute for educational purposes.
