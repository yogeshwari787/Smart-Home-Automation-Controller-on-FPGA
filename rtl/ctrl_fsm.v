// =============================================================================
// Module      : ctrl_fsm
// Description : Master Control FSM for Smart Home Automation Controller.
//               Manages four operating modes (MANUAL, SENSOR_AUTO, SCHEDULE,
//               ALARM) with strict priority. Drives PWM duty cycles for 4
//               lights and 2 fans, plus 4 relay outputs.
// Author      : Student
// Date        : 2025-01-01
// =============================================================================
//
// FSM STATE DIAGRAM:
//
//   +----------+   overcur=1      +---------+
//   | S_MANUAL |----------------->| S_ALARM |<---+
//   +----------+                  +---------+    |
//       |  ^                           |         |
//  any  |  | manual_evt           overcur        |
//  btn  |  |      +-------------> cleared        |
//  -----+  |      |                    |         |
//            |    |              +-----------+   | overcur
//            |    |              | S_AUTO    |---+
//            |    |              | (sensors) |
//            |    |              +-----------+
//            |    |                    |
//            +----+              +-----------+
//                                | S_SCHED   |
//                                | (timer)   |
//                                +-----------+
//
// PRIORITY (highest to lowest):
//   ALARM (3) > MANUAL (0) > AUTO (2) > SCHED (1)
//
// =============================================================================

`timescale 1ns / 1ps
`default_nettype none

module ctrl_fsm (
    // --- Clock and Reset ---
    input  wire       clk,         // System clock 50 MHz
    input  wire       rst_n,       // Active-low synchronous reset
    input  wire       tick_10,     // 10 Hz tick for FSM timing (100ms per tick)

    // --- Sensor Inputs (already debounced) ---
    input  wire       pir,         // PIR motion sensor: 1=motion detected
    input  wire       dark,        // LDR: 1=dark environment, 0=bright
    input  wire       overcur,     // Over-current detector: 1=fault detected

    // --- Manual Button Events ---
    input  wire       manual_evt,  // Any button changed (logical OR of all pulses)
    input  wire       b0_pulse,    // Button 0 rising-edge pulse (toggle L0)
    input  wire       b1_pulse,    // Button 1 rising-edge pulse (toggle L1)
    input  wire       b2_pulse,    // Button 2 rising-edge pulse (toggle F0)
    input  wire       b3_pulse,    // Button 3 rising-edge pulse (toggle relay 0)

    // --- UART/IoT Scene Commands ---
    input  wire       cmd_set_scene,    // Strobe: LOAD_SCENE command received
    input  wire [2:0] cmd_scene_idx,    // Scene index from UART command

    // --- Schedule Commands ---
    input  wire       sched_set_scene,  // Strobe: scheduler triggers a scene
    input  wire [2:0] sched_scene_idx,  // Scene index from scheduler

    // --- UART Duty Override Commands ---
    input  wire       cmd_duty_valid,   // Strobe: SET_DUTY command received
    input  wire [3:0] cmd_ch,           // Channel: 0=L0,1=L1,2=L2,3=L3,4=F0,5=F1
    input  wire [7:0] cmd_duty_val,     // Duty value to set

    // --- UART Relay Command ---
    input  wire       cmd_relay_valid,  // Strobe: SET_RELAY command received
    input  wire [3:0] cmd_relay_mask,   // New relay mask from UART

    // --- Scene Data Inputs (from scenes.v) ---
    input  wire [7:0] scene_L0,    // Light 0 duty from scene ROM
    input  wire [7:0] scene_L1,    // Light 1 duty from scene ROM
    input  wire [7:0] scene_L2,    // Light 2 duty from scene ROM
    input  wire [7:0] scene_L3,    // Light 3 duty from scene ROM
    input  wire [7:0] scene_F0,    // Fan 0 duty from scene ROM
    input  wire [7:0] scene_F1,    // Fan 1 duty from scene ROM
    input  wire [3:0] scene_R,     // Relay mask from scene ROM

    // --- Night Mode ---
    input  wire       night_mode,  // 1=cap all duties at 40 for sleep comfort

    // --- Outputs ---
    output reg  [7:0] dutyL0,      // Light 0 PWM duty cycle
    output reg  [7:0] dutyL1,      // Light 1 PWM duty cycle
    output reg  [7:0] dutyL2,      // Light 2 PWM duty cycle
    output reg  [7:0] dutyL3,      // Light 3 PWM duty cycle
    output reg  [7:0] dutyF0,      // Fan 0 PWM duty cycle
    output reg  [7:0] dutyF1,      // Fan 1 PWM duty cycle
    output reg  [3:0] relays,      // Relay output mask
    output reg        alarm_active, // HIGH when in ALARM state
    output reg  [1:0] mode_out     // Current FSM state for LED display
);

    // =========================================================================
    // STATE ENCODING
    //   Using 2-bit one-hot safe encoding via localparams for Verilog-2001
    //   compatibility. (SystemVerilog enum syntax used as comment reference.)
    // =========================================================================
    //   typedef enum logic [1:0] {
    //       S_MANUAL = 2'b00,
    //       S_SCHED  = 2'b01,
    //       S_AUTO   = 2'b10,
    //       S_ALARM  = 2'b11
    //   } state_t;
    localparam [1:0] S_MANUAL = 2'b00; // Manual button control mode
    localparam [1:0] S_SCHED  = 2'b01; // Schedule/preset mode
    localparam [1:0] S_AUTO   = 2'b10; // Sensor-based automatic mode
    localparam [1:0] S_ALARM  = 2'b11; // Over-current alarm (highest priority)

    // =========================================================================
    // INTERNAL REGISTERS
    // =========================================================================

    // Current and next FSM state
    reg [1:0] state, next_state;

    // Manual-mode toggle states for each output
    reg       l0_toggle;    // 0=OFF, 1=ON(200) for light 0
    reg       l1_toggle;    // 0=OFF, 1=ON(200) for light 1
    reg       f0_toggle;    // 0=OFF, 1=ON(150) for fan 0
    reg       r0_toggle;    // 0=OFF, 1=ON for relay 0

    // Auto-mode idle timer (counts 10 Hz ticks of no-PIR)
    // 30 ticks = 3 seconds of no motion before lights turn off
    localparam [4:0] AUTO_IDLE_TICKS = 5'd30;
    reg [4:0]  idle_cnt;    // Idle counter for sensor auto mode

    // 16-bit general idle counter (resets on PIR pulse)
    reg [15:0] pir_idle_cnt;

    // Night mode duty cap value
    localparam [7:0] NIGHT_CAP = 8'd40;

    // Scene output registers (intermediate before night-mode capping)
    reg [7:0] raw_L0, raw_L1, raw_L2, raw_L3;
    reg [7:0] raw_F0, raw_F1;
    reg [3:0] raw_R;

    // =========================================================================
    // HELPER FUNCTION: cap(duty) — apply night mode cap
    //   If night_mode=1 and duty > NIGHT_CAP, return NIGHT_CAP; else duty.
    //   Implemented inline in the output assignment block.
    // =========================================================================

    // =========================================================================
    // SEQUENTIAL BLOCK 1: State register
    //   Updates the FSM state on every clock edge.
    //   Synchronous active-low reset returns to MANUAL state.
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_MANUAL; // Safe default: manual mode
        end else begin
            state <= next_state; // Advance to computed next state
        end
    end

    // =========================================================================
    // COMBINATIONAL BLOCK 1: Next-state logic
    //   Computes next_state based on current state and inputs.
    //   Priority order enforced: ALARM > MANUAL > AUTO > SCHED
    // =========================================================================
    always @(*) begin
        next_state = state; // Default: stay in current state

        case (state)
            // ------------------------------------------------------------------
            // MANUAL state: Wall buttons control outputs directly.
            //   Exit to ALARM if over-current detected (highest priority).
            //   Stay in MANUAL on any button activity.
            // ------------------------------------------------------------------
            S_MANUAL: begin
                if (overcur) begin
                    next_state = S_ALARM; // Over-current: emergency override
                end else if (cmd_set_scene) begin
                    next_state = S_AUTO;  // UART scene command -> auto mode
                end
                // else: stay in MANUAL
            end

            // ------------------------------------------------------------------
            // SENSOR AUTO state: PIR + LDR drive scene selection.
            //   Exit to ALARM on over-current.
            //   Return to MANUAL on button press.
            // ------------------------------------------------------------------
            S_AUTO: begin
                if (overcur) begin
                    next_state = S_ALARM;  // Emergency override
                end else if (manual_evt) begin
                    next_state = S_MANUAL; // User presses button: take control
                end
                // else: stay in AUTO
            end

            // ------------------------------------------------------------------
            // SCHEDULE state: Scene preset plays from scheduler.
            //   Exit to ALARM on over-current.
            //   Return to MANUAL on button press.
            // ------------------------------------------------------------------
            S_SCHED: begin
                if (overcur) begin
                    next_state = S_ALARM;  // Emergency override
                end else if (manual_evt) begin
                    next_state = S_MANUAL; // User overrides schedule
                end
                // else: stay in SCHED
            end

            // ------------------------------------------------------------------
            // ALARM state: Over-current fault has been detected.
            //   Only exit when over-current is cleared.
            //   No manual exit allowed -- safety requirement.
            // ------------------------------------------------------------------
            S_ALARM: begin
                if (!overcur) begin
                    next_state = S_MANUAL; // Fault cleared: return to manual
                end
                // else: stay in ALARM until fault clears
            end

            default: next_state = S_MANUAL; // Undefined state: safe fallback
        endcase
    end

    // =========================================================================
    // SEQUENTIAL BLOCK 2: Manual mode toggle registers
    //   Each button toggles its associated output between OFF and a preset value.
    //   Resets to OFF on system reset or when entering non-MANUAL state.
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            l0_toggle <= 1'b0; // L0 starts OFF
            l1_toggle <= 1'b0; // L1 starts OFF
            f0_toggle <= 1'b0; // F0 starts OFF
            r0_toggle <= 1'b0; // R0 starts OFF
        end else begin
            // Toggle on button press regardless of state (state machine handles output)
            if (b0_pulse) l0_toggle <= ~l0_toggle; // Button 0: toggle L0
            if (b1_pulse) l1_toggle <= ~l1_toggle; // Button 1: toggle L1
            if (b2_pulse) f0_toggle <= ~f0_toggle; // Button 2: toggle F0
            if (b3_pulse) r0_toggle <= ~r0_toggle; // Button 3: toggle relay 0
        end
    end

    // =========================================================================
    // SEQUENTIAL BLOCK 3: Idle counter for AUTO mode
    //   Counts 10 Hz ticks of no PIR motion.
    //   Resets to zero whenever PIR is active.
    //   When count reaches AUTO_IDLE_TICKS, lights go to scene 0 (OFF).
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            idle_cnt <= 5'd0; // Reset idle counter
        end else if (tick_10) begin
            if (pir) begin
                idle_cnt <= 5'd0; // Motion detected: reset idle timer
            end else if (idle_cnt < AUTO_IDLE_TICKS) begin
                idle_cnt <= idle_cnt + 5'd1; // No motion: count up
            end
        end
    end

    // =========================================================================
    // SEQUENTIAL BLOCK 4: PIR 16-bit idle counter
    //   General-purpose counter that resets on any PIR pulse.
    //   Can be used for power management or extended away detection.
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            pir_idle_cnt <= 16'd0;
        end else if (tick_10) begin
            if (pir) begin
                pir_idle_cnt <= 16'd0;           // Reset on motion
            end else begin
                pir_idle_cnt <= pir_idle_cnt + 16'd1; // Count ticks without motion
            end
        end
    end

    // =========================================================================
    // SEQUENTIAL BLOCK 5: Output register computation
    //   Calculates raw_* duty values based on current FSM state.
    //   Night mode capping applied in the output assignment block.
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            // Safe reset: everything off
            raw_L0 <= 8'd0;   raw_L1 <= 8'd0;
            raw_L2 <= 8'd0;   raw_L3 <= 8'd0;
            raw_F0 <= 8'd0;   raw_F1 <= 8'd0;
            raw_R  <= 4'b0000;
        end else begin
            case (state)
                // --------------------------------------------------------------
                // ALARM STATE: Safety emergency response
                //   - All relays OFF (de-energize all loads)
                //   - All lights FULL ON (255) for visibility and evacuation aid
                //   - Fans stay OFF (reduce fire spread risk)
                // --------------------------------------------------------------
                S_ALARM: begin
                    raw_L0 <= 8'd255;   // Full brightness for visibility
                    raw_L1 <= 8'd255;
                    raw_L2 <= 8'd255;
                    raw_L3 <= 8'd255;
                    raw_F0 <= 8'd0;     // Fans off (fire safety)
                    raw_F1 <= 8'd0;
                    raw_R  <= 4'b0000;  // All relays de-energized (safety)
                end

                // --------------------------------------------------------------
                // MANUAL STATE: Button-controlled toggle operation
                //   b0 -> toggles L0 between 0 and 200
                //   b1 -> toggles L1 between 0 and 200
                //   b2 -> toggles F0 between 0 and 150
                //   b3 -> toggles relays[0]
                //   Other channels default to 0 in manual mode
                // --------------------------------------------------------------
                S_MANUAL: begin
                    // UART duty override takes priority over toggle state
                    if (cmd_duty_valid) begin
                        case (cmd_ch)
                            4'd0: raw_L0 <= cmd_duty_val;
                            4'd1: raw_L1 <= cmd_duty_val;
                            4'd2: raw_L2 <= cmd_duty_val;
                            4'd3: raw_L3 <= cmd_duty_val;
                            4'd4: raw_F0 <= cmd_duty_val;
                            4'd5: raw_F1 <= cmd_duty_val;
                            default: ; // Unknown channel: ignore
                        endcase
                    end else begin
                        // Button-toggled manual control
                        raw_L0 <= l0_toggle ? 8'd200 : 8'd0; // b0: 200 or off
                        raw_L1 <= l1_toggle ? 8'd200 : 8'd0; // b1: 200 or off
                        raw_L2 <= 8'd0;                        // L2 not button-mapped
                        raw_L3 <= 8'd0;                        // L3 not button-mapped
                        raw_F0 <= f0_toggle ? 8'd150 : 8'd0; // b2: 150 or off
                        raw_F1 <= 8'd0;                        // F1 not button-mapped
                    end
                    // Relay override from UART or toggle
                    if (cmd_relay_valid) begin
                        raw_R <= cmd_relay_mask;
                    end else begin
                        raw_R <= {3'b000, r0_toggle}; // b3: relay 0 toggle
                    end
                end

                // --------------------------------------------------------------
                // SENSOR AUTO STATE: PIR + LDR determine scene
                //   PIR=1 AND dark=1 -> load Scene 1 (Evening ambience)
                //   After AUTO_IDLE_TICKS of no PIR -> load Scene 0 (OFF)
                //   UART scene command can override
                // --------------------------------------------------------------
                S_AUTO: begin
                    if (cmd_set_scene) begin
                        // UART explicitly requested a scene
                        raw_L0 <= scene_L0;
                        raw_L1 <= scene_L1;
                        raw_L2 <= scene_L2;
                        raw_L3 <= scene_L3;
                        raw_F0 <= scene_F0;
                        raw_F1 <= scene_F1;
                        raw_R  <= scene_R;
                    end else if (pir && dark) begin
                        // Motion in dark room: use Evening scene values directly
                        raw_L0 <= 8'd40;    // Evening L0
                        raw_L1 <= 8'd20;    // Evening L1
                        raw_L2 <= 8'd10;    // Evening L2
                        raw_L3 <= 8'd0;     // Evening L3
                        raw_F0 <= 8'd0;     // Evening F0
                        raw_F1 <= 8'd0;     // Evening F1
                        raw_R  <= 4'b0001;  // Evening R (socket 0)
                    end else if (idle_cnt >= AUTO_IDLE_TICKS) begin
                        // No motion for 3 seconds: turn everything off
                        raw_L0 <= 8'd0;
                        raw_L1 <= 8'd0;
                        raw_L2 <= 8'd0;
                        raw_L3 <= 8'd0;
                        raw_F0 <= 8'd0;
                        raw_F1 <= 8'd0;
                        raw_R  <= 4'b0000;
                    end
                    // else: hold current values (no change)
                end

                // --------------------------------------------------------------
                // SCHEDULE STATE: Load scene from scheduler
                //   sched_set_scene strobe triggers scene load from scene ROM
                // --------------------------------------------------------------
                S_SCHED: begin
                    if (sched_set_scene) begin
                        raw_L0 <= scene_L0;
                        raw_L1 <= scene_L1;
                        raw_L2 <= scene_L2;
                        raw_L3 <= scene_L3;
                        raw_F0 <= scene_F0;
                        raw_F1 <= scene_F1;
                        raw_R  <= scene_R;
                    end
                    // else: hold previous scene values
                end

                default: begin
                    // Undefined state: safe fallback
                    raw_L0 <= 8'd0; raw_L1 <= 8'd0;
                    raw_L2 <= 8'd0; raw_L3 <= 8'd0;
                    raw_F0 <= 8'd0; raw_F1 <= 8'd0;
                    raw_R  <= 4'b0000;
                end
            endcase
        end
    end

    // =========================================================================
    // COMBINATIONAL BLOCK 2: Output assignment with night-mode cap
    //   After raw values are computed, apply night mode clipping.
    //   Night mode caps any duty above NIGHT_CAP (40) to NIGHT_CAP.
    //   ALARM state bypasses night mode cap (full brightness required).
    //   Relay and alarm_active assigned directly.
    // =========================================================================
    always @(*) begin
        // Night mode cap helper (inline function using ternary)
        // If night_mode=1 and not in ALARM: cap duties to NIGHT_CAP
        if (night_mode && (state != S_ALARM)) begin
            dutyL0 = (raw_L0 > NIGHT_CAP) ? NIGHT_CAP : raw_L0;
            dutyL1 = (raw_L1 > NIGHT_CAP) ? NIGHT_CAP : raw_L1;
            dutyL2 = (raw_L2 > NIGHT_CAP) ? NIGHT_CAP : raw_L2;
            dutyL3 = (raw_L3 > NIGHT_CAP) ? NIGHT_CAP : raw_L3;
            dutyF0 = (raw_F0 > NIGHT_CAP) ? NIGHT_CAP : raw_F0;
            dutyF1 = (raw_F1 > NIGHT_CAP) ? NIGHT_CAP : raw_F1;
        end else begin
            // Normal mode: pass values through unchanged
            dutyL0 = raw_L0;
            dutyL1 = raw_L1;
            dutyL2 = raw_L2;
            dutyL3 = raw_L3;
            dutyF0 = raw_F0;
            dutyF1 = raw_F1;
        end

        // Relay output: directly from raw register (no night-mode effect on relays)
        relays = raw_R;

        // Alarm indicator: HIGH only in ALARM state
        alarm_active = (state == S_ALARM) ? 1'b1 : 1'b0;

        // Mode display: expose current state on LEDs
        mode_out = state;
    end

endmodule
`default_nettype wire
// =============================================================================
// END OF ctrl_fsm.v
// =============================================================================
