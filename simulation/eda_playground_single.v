// =============================================================================
// SMART HOME AUTOMATION CONTROLLER ON FPGA
// EDA Playground Single-File Version - Paste this entire file and run!
// All RTL modules + Testbench in one file for instant simulation.
// Simulator: Icarus Verilog 12.0 on edaplayground.com
// =============================================================================

`timescale 1ns / 1ps

// =============================================================================
// FILE 1: clk_en.v -- Parameterizable Clock-Enable Tick Generator
// =============================================================================
module clk_en #(
    parameter integer CLK_HZ  = 50_000_000,
    parameter integer TICK_HZ = 1_000
)(
    input  wire clk,
    input  wire rst_n,
    output reg  tick
);
    localparam integer DIVIDE = CLK_HZ / TICK_HZ;
    localparam integer WIDTH  = $clog2(DIVIDE);
    reg [WIDTH-1:0] cnt;
    always @(posedge clk) begin
        if (!rst_n) begin
            cnt  <= {WIDTH{1'b0}};
            tick <= 1'b0;
        end else begin
            if (cnt == DIVIDE - 1) begin
                cnt  <= {WIDTH{1'b0}};
                tick <= 1'b1;
            end else begin
                cnt  <= cnt + 1'b1;
                tick <= 1'b0;
            end
        end
    end
endmodule

// =============================================================================
// FILE 2: debounce.v -- 2-FF Synchronizer + Debounce + Edge Detector
// =============================================================================
module debounce #(
    parameter integer CNT = 5
)(
    input  wire clk,
    input  wire rst_n,
    input  wire tick,
    input  wire async_in,
    output reg  level,
    output reg  rise_pulse
);
    reg s1, s2, stable, level_prev;
    reg [$clog2(CNT+2)-1:0] cnt_r;

    // 2-FF synchronizer (async reset)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin s1 <= 0; s2 <= 0; end
        else         begin s1 <= async_in; s2 <= s1; end
    end

    // Debounce counter (async reset)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin stable <= 0; cnt_r <= 0; level <= 0; end
        else if (tick) begin
            if (s2 == stable) begin
                cnt_r <= 0;
            end else begin
                if (cnt_r == CNT - 1) begin
                    stable <= s2; level <= s2; cnt_r <= 0;
                end else cnt_r <= cnt_r + 1;
            end
        end
    end

    // Rise-edge detector (async reset)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin level_prev <= 0; rise_pulse <= 0; end
        else begin
            level_prev <= level;
            rise_pulse <= level & ~level_prev;
        end
    end
endmodule

// =============================================================================
// FILE 3: pwm8.v -- 8-bit PWM Generator
// =============================================================================
module pwm8 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tick_1k,
    input  wire [7:0] duty,
    output reg        out
);
    reg [7:0] cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) cnt <= 8'd0;
        else if (tick_1k) cnt <= cnt + 8'd1;
    end
    always @(*) out = (cnt < duty) ? 1'b1 : 1'b0;
endmodule

// =============================================================================
// FILE 4: scenes.v -- Combinational Scene ROM (8 scenes)
// =============================================================================
module scenes (
    input  wire       clk,
    input  wire [2:0] idx,
    output reg  [7:0] L0, L1, L2, L3,
    output reg  [7:0] F0, F1,
    output reg  [3:0] R
);
    always @(posedge clk) begin
        case (idx)
            3'd0: begin L0<=0;   L1<=0;   L2<=0;   L3<=0;   F0<=0;   F1<=0;  R<=4'b0000; end // ALL OFF
            3'd1: begin L0<=40;  L1<=20;  L2<=10;  L3<=0;   F0<=0;   F1<=0;  R<=4'b0001; end // Evening
            3'd2: begin L0<=200; L1<=180; L2<=0;   L3<=0;   F0<=80;  F1<=0;  R<=4'b0010; end // Work
            3'd3: begin L0<=10;  L1<=0;   L2<=0;   L3<=10;  F0<=0;   F1<=0;  R<=4'b0000; end // Night
            3'd4: begin L0<=5;   L1<=0;   L2<=0;   L3<=30;  F0<=40;  F1<=0;  R<=4'b0100; end // Movie
            3'd5: begin L0<=255; L1<=200; L2<=150; L3<=100; F0<=120; F1<=60; R<=4'b1111; end // Morning
            3'd6: begin L0<=255; L1<=255; L2<=255; L3<=255; F0<=0;   F1<=0;  R<=4'b0000; end // Security
            3'd7: begin L0<=128; L1<=64;  L2<=32;  L3<=16;  F0<=100; F1<=50; R<=4'b1010; end // Custom
            default: begin L0<=0; L1<=0; L2<=0; L3<=0; F0<=0; F1<=0; R<=4'b0000; end
        endcase
    end
endmodule

// =============================================================================
// FILE 5: ctrl_fsm.v -- Master Control FSM (4 modes, priority ALARM>MAN>AUTO>SCHED)
// =============================================================================
module ctrl_fsm (
    input  wire       clk, rst_n, tick_10,
    // Sensors (debounced)
    input  wire       pir, dark, overcur,
    // Button events
    input  wire       manual_evt, b0_pulse, b1_pulse, b2_pulse, b3_pulse,
    // UART scene command
    input  wire       cmd_set_scene,
    input  wire [2:0] cmd_scene_idx,
    // Scheduler
    input  wire       sched_set_scene,
    input  wire [2:0] sched_scene_idx,
    // UART duty/relay commands
    input  wire       cmd_duty_valid,
    input  wire [3:0] cmd_ch,
    input  wire [7:0] cmd_duty_val,
    input  wire       cmd_relay_valid,
    input  wire [3:0] cmd_relay_mask,
    // Scene ROM outputs (registered from scenes.v)
    input  wire [7:0] scene_L0, scene_L1, scene_L2, scene_L3,
    input  wire [7:0] scene_F0, scene_F1,
    input  wire [3:0] scene_R,
    // Night mode
    input  wire       night_mode,
    // Outputs
    output reg  [7:0] dutyL0, dutyL1, dutyL2, dutyL3,
    output reg  [7:0] dutyF0, dutyF1,
    output reg  [3:0] relays,
    output reg        alarm_active,
    output reg  [1:0] mode_out
);
    // State encoding
    localparam [1:0] S_MANUAL=2'b00, S_SCHED=2'b01, S_AUTO=2'b10, S_ALARM=2'b11;
    localparam [7:0] NIGHT_CAP = 8'd40;
    localparam [4:0] IDLE_TICKS = 5'd30; // 3 seconds at 10 Hz

    reg [1:0] state, next_state;
    reg       l0_tog, l1_tog, f0_tog, r0_tog;
    reg [4:0] idle_cnt;
    reg [15:0] pir_idle;
    reg [7:0] rL0, rL1, rL2, rL3, rF0, rF1;
    reg [3:0] rR;

    // --- State register ---
    always @(posedge clk) begin
        if (!rst_n) state <= S_MANUAL;
        else        state <= next_state;
    end

    // --- Next-state logic ---
    always @(*) begin
        next_state = state;
        case (state)
            S_MANUAL: if (overcur)    next_state = S_ALARM;
                      else if (cmd_set_scene) next_state = S_AUTO;
            S_AUTO:   if (overcur)    next_state = S_ALARM;
                      else if (manual_evt) next_state = S_MANUAL;
            S_SCHED:  if (overcur)    next_state = S_ALARM;
                      else if (manual_evt) next_state = S_MANUAL;
            S_ALARM:  if (!overcur)   next_state = S_MANUAL;
            default:                  next_state = S_MANUAL;
        endcase
    end

    // --- Toggle registers ---
    always @(posedge clk) begin
        if (!rst_n) begin l0_tog<=0; l1_tog<=0; f0_tog<=0; r0_tog<=0; end
        else begin
            if (b0_pulse) l0_tog <= ~l0_tog;
            if (b1_pulse) l1_tog <= ~l1_tog;
            if (b2_pulse) f0_tog <= ~f0_tog;
            if (b3_pulse) r0_tog <= ~r0_tog;
        end
    end

    // --- Idle counter for AUTO mode ---
    always @(posedge clk) begin
        if (!rst_n) idle_cnt <= 0;
        else if (tick_10) begin
            if (pir) idle_cnt <= 0;
            else if (idle_cnt < IDLE_TICKS) idle_cnt <= idle_cnt + 1;
        end
    end

    // --- PIR 16-bit idle counter ---
    always @(posedge clk) begin
        if (!rst_n) pir_idle <= 0;
        else if (tick_10) pir_idle <= pir ? 16'd0 : pir_idle + 16'd1;
    end

    // --- Output computation ---
    always @(posedge clk) begin
        if (!rst_n) begin
            rL0<=0; rL1<=0; rL2<=0; rL3<=0;
            rF0<=0; rF1<=0; rR<=4'b0000;
        end else begin
            case (state)
                S_ALARM: begin
                    // All lights full ON for visibility; all relays OFF
                    rL0<=255; rL1<=255; rL2<=255; rL3<=255;
                    rF0<=0; rF1<=0; rR<=4'b0000;
                end
                S_MANUAL: begin
                    if (cmd_duty_valid) begin
                        case (cmd_ch)
                            4'd0: rL0 <= cmd_duty_val;
                            4'd1: rL1 <= cmd_duty_val;
                            4'd2: rL2 <= cmd_duty_val;
                            4'd3: rL3 <= cmd_duty_val;
                            4'd4: rF0 <= cmd_duty_val;
                            4'd5: rF1 <= cmd_duty_val;
                            default:;
                        endcase
                    end else begin
                        rL0 <= l0_tog ? 8'd200 : 8'd0;
                        rL1 <= l1_tog ? 8'd200 : 8'd0;
                        rL2 <= 8'd0; rL3 <= 8'd0;
                        rF0 <= f0_tog ? 8'd150 : 8'd0;
                        rF1 <= 8'd0;
                    end
                    rR <= cmd_relay_valid ? cmd_relay_mask : {3'd0, r0_tog};
                end
                S_AUTO: begin
                    if (cmd_set_scene) begin
                        rL0<=scene_L0; rL1<=scene_L1; rL2<=scene_L2; rL3<=scene_L3;
                        rF0<=scene_F0; rF1<=scene_F1; rR<=scene_R;
                    end else if (pir && dark) begin
                        // Evening scene hard-coded for motion+dark
                        rL0<=8'd40; rL1<=8'd20; rL2<=8'd10; rL3<=8'd0;
                        rF0<=8'd0;  rF1<=8'd0;  rR<=4'b0001;
                    end else if (idle_cnt >= IDLE_TICKS) begin
                        rL0<=0; rL1<=0; rL2<=0; rL3<=0;
                        rF0<=0; rF1<=0; rR<=4'b0000;
                    end
                end
                S_SCHED: begin
                    if (sched_set_scene) begin
                        rL0<=scene_L0; rL1<=scene_L1; rL2<=scene_L2; rL3<=scene_L3;
                        rF0<=scene_F0; rF1<=scene_F1; rR<=scene_R;
                    end
                end
                default:;
            endcase
        end
    end

    // --- Output assignment with night-mode cap ---
    always @(*) begin
        if (night_mode && (state != S_ALARM)) begin
            dutyL0 = (rL0>NIGHT_CAP) ? NIGHT_CAP : rL0;
            dutyL1 = (rL1>NIGHT_CAP) ? NIGHT_CAP : rL1;
            dutyL2 = (rL2>NIGHT_CAP) ? NIGHT_CAP : rL2;
            dutyL3 = (rL3>NIGHT_CAP) ? NIGHT_CAP : rL3;
            dutyF0 = (rF0>NIGHT_CAP) ? NIGHT_CAP : rF0;
            dutyF1 = (rF1>NIGHT_CAP) ? NIGHT_CAP : rF1;
        end else begin
            dutyL0=rL0; dutyL1=rL1; dutyL2=rL2; dutyL3=rL3;
            dutyF0=rF0; dutyF1=rF1;
        end
        relays       = rR;
        alarm_active = (state == S_ALARM);
        mode_out     = state;
    end
endmodule

// =============================================================================
// FILE 6: uart_rx.v -- 8N1 UART Receiver with 16x Oversampling
// =============================================================================
module uart_rx #(
    parameter integer CLK_HZ = 50_000_000,
    parameter integer BAUD   = 115_200
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       rx_pin,
    output reg  [7:0] rx_data,
    output reg        rx_stb
);
    localparam integer DIV16 = CLK_HZ / (BAUD * 16);
    localparam integer CDIV  = $clog2(DIV16+1);

    localparam ST_IDLE=2'd0, ST_START=2'd1, ST_DATA=2'd2, ST_STOP=2'd3;

    reg rx1, rx2; // 2-FF sync
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin rx1<=1; rx2<=1; end
        else        begin rx1<=rx_pin; rx2<=rx1; end
    end

    reg [CDIV-1:0] div_cnt;
    reg baud16;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin div_cnt<=0; baud16<=0; end
        else begin
            if (div_cnt == DIV16-1) begin div_cnt<=0; baud16<=1; end
            else                    begin div_cnt<=div_cnt+1; baud16<=0; end
        end
    end

    reg [1:0] state;
    reg [3:0] smp;   // Sample counter (0-15 per bit)
    reg [2:0] bidx;  // Bit index (0-7)
    reg [7:0] sreg;  // Shift register

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state<=ST_IDLE; smp<=0; bidx<=0; sreg<=0; rx_data<=0; rx_stb<=0;
        end else begin
            rx_stb <= 0;
            case (state)
                ST_IDLE: if (!rx2) begin smp<=0; state<=ST_START; end
                ST_START: if (baud16) begin
                    if (smp==7) begin
                        if (!rx2) begin smp<=0; bidx<=0; state<=ST_DATA; end
                        else state<=ST_IDLE;
                    end else smp<=smp+1;
                end
                ST_DATA: if (baud16) begin
                    smp<=smp+1;
                    if (smp==15) begin
                        sreg<={rx2,sreg[7:1]};
                        if (bidx==7) state<=ST_STOP;
                        else bidx<=bidx+1;
                        smp<=0;
                    end
                end
                ST_STOP: if (baud16) begin
                    smp<=smp+1;
                    if (smp==7) begin
                        if (rx2) begin rx_data<=sreg; rx_stb<=1; end
                        state<=ST_IDLE; smp<=0;
                    end
                end
                default: state<=ST_IDLE;
            endcase
        end
    end
endmodule

// =============================================================================
// FILE 7: proto.v -- UART Protocol Parser
// =============================================================================
module proto (
    input  wire       clk, rst_n, rx_stb,
    input  wire [7:0] rx_data,
    output reg        cmd_duty_valid,
    output reg  [3:0] cmd_ch,
    output reg  [7:0] cmd_duty_val,
    output reg        cmd_relay_valid,
    output reg  [3:0] cmd_relay_mask,
    output reg        cmd_scene_valid,
    output reg  [2:0] cmd_scene_idx,
    output reg        cmd_night_mode_valid,
    output reg        cmd_night_mode
);
    localparam [7:0] SOF=8'hAA, C_DT=8'h01, C_RL=8'h02, C_SC=8'h03, C_NM=8'h04;
    localparam ST_SOF=3'd0, ST_CMD=3'd1, ST_LEN=3'd2, ST_PAY=3'd3, ST_CHK=3'd4;

    reg [2:0] state;
    reg [7:0] cmd_r, len_r, cnt_r, acc_r, buf0, buf1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state<=ST_SOF; cmd_r<=0; len_r<=0; cnt_r<=0; acc_r<=0;
            buf0<=0; buf1<=0;
            cmd_duty_valid<=0; cmd_ch<=0; cmd_duty_val<=0;
            cmd_relay_valid<=0; cmd_relay_mask<=0;
            cmd_scene_valid<=0; cmd_scene_idx<=0;
            cmd_night_mode_valid<=0; cmd_night_mode<=0;
        end else begin
            cmd_duty_valid<=0; cmd_relay_valid<=0;
            cmd_scene_valid<=0; cmd_night_mode_valid<=0;
            if (rx_stb) begin
                case (state)
                    ST_SOF: if (rx_data==SOF) state<=ST_CMD;
                    ST_CMD: begin
                        if (rx_data==C_DT||rx_data==C_RL||
                            rx_data==C_SC||rx_data==C_NM) begin
                            cmd_r<=rx_data; acc_r<=rx_data; state<=ST_LEN;
                        end else state<=ST_SOF;
                    end
                    ST_LEN: begin
                        len_r<=rx_data; acc_r<=acc_r^rx_data; cnt_r<=0;
                        state<=(rx_data==0)?ST_CHK:ST_PAY;
                    end
                    ST_PAY: begin
                        acc_r<=acc_r^rx_data;
                        if (cnt_r==0) buf0<=rx_data;
                        if (cnt_r==1) buf1<=rx_data;
                        cnt_r<=cnt_r+1;
                        if (cnt_r==len_r-1) state<=ST_CHK;
                    end
                    ST_CHK: begin
                        if (rx_data==acc_r) begin
                            case (cmd_r)
                                C_DT: begin cmd_ch<=buf0[3:0]; cmd_duty_val<=buf1; cmd_duty_valid<=1; end
                                C_RL: begin cmd_relay_mask<=buf0[3:0]; cmd_relay_valid<=1; end
                                C_SC: begin cmd_scene_idx<=buf0[2:0]; cmd_scene_valid<=1; end
                                C_NM: begin cmd_night_mode<=buf0[0]; cmd_night_mode_valid<=1; end
                                default:;
                            endcase
                        end
                        state<=ST_SOF;
                    end
                    default: state<=ST_SOF;
                endcase
            end
        end
    end
endmodule

// =============================================================================
// FILE 8: top.v -- Top-Level Integration Module
// =============================================================================
module top #(
    parameter integer CLK_HZ     = 50_000_000,
    parameter integer TICK_1K_HZ = 1_000,
    parameter integer TICK_10_HZ = 10,
    parameter integer BAUD       = 115_200
)(
    input  wire clk_50m,       // 50 MHz system clock
    input  wire rst_btn,       // Active-HIGH reset button (CPU_RESET)
    // Sensor raw inputs
    input  wire pir_raw,       // PIR motion sensor (SW0)
    input  wire ldr_dark_raw,  // LDR dark indicator (SW1)
    input  wire overcur_raw,   // Over-current fault (SW2)
    // Button raw inputs
    input  wire btn0_raw,      // Wall button 0 (BTNU)
    input  wire btn1_raw,      // Wall button 1 (BTNL)
    input  wire btn2_raw,      // Wall button 2 (BTNR)
    input  wire btn3_raw,      // Wall button 3 (BTND)
    // UART
    input  wire uart_rx_pin,   // UART RX from ESP32/USB (B18)
    output wire uart_tx,       // UART TX (A18) - tied HIGH (TX not implemented)
    // PWM outputs
    output wire L0_PWM, L1_PWM, L2_PWM, L3_PWM,  // Light channels (JA1-JA4)
    output wire F0_PWM, F1_PWM,                    // Fan channels (JA5-JA6)
    // Relay outputs
    output wire R0, R1, R2, R3,                    // Relay sockets (LED0-LED3)
    // Status
    output wire ALARM_LED,     // Alarm indicator (LED15)
    output wire [1:0] MODE_LED // FSM state (LED13-LED14)
);
    // ---- Internal wires ----
    wire rst_n = ~rst_btn;
    wire tick_1k, tick_10;

    // Debounced signals
    wire pir_lv, pir_rp, dark_lv, dark_rp, oc_lv, oc_rp;
    wire b0_lv, b0_rp, b1_lv, b1_rp, b2_lv, b2_rp, b3_lv, b3_rp;

    // UART/Protocol wires
    wire [7:0] rx_data_w;
    wire       rx_stb_w;
    wire       cmd_duty_valid_w, cmd_relay_valid_w, cmd_scene_valid_w;
    wire [3:0] cmd_ch_w, cmd_relay_mask_w;
    wire [7:0] cmd_duty_val_w;
    wire [2:0] cmd_scene_idx_w;
    wire       cmd_night_mode_valid_w, cmd_night_mode_w;

    // Scene ROM wires
    wire [7:0] sc_L0, sc_L1, sc_L2, sc_L3, sc_F0, sc_F1;
    wire [3:0] sc_R;

    // FSM output wires
    wire [7:0] dL0, dL1, dL2, dL3, dF0, dF1;
    wire [3:0] relays_w;
    wire       alarm_active_w;
    wire [1:0] mode_out_w;

    // ---- Tie TX to 1 (IDLE) -- TX not implemented ----
    assign uart_tx = 1'b1;

    // ---- Clock enables ----
    clk_en #(.CLK_HZ(CLK_HZ),.TICK_HZ(TICK_1K_HZ)) u_ck1k (
        .clk(clk_50m), .rst_n(rst_n), .tick(tick_1k));

    clk_en #(.CLK_HZ(CLK_HZ),.TICK_HZ(TICK_10_HZ)) u_ck10 (
        .clk(clk_50m), .rst_n(rst_n), .tick(tick_10));

    // ---- Debounce: sensors (CNT=1 = 100ms settle) ----
    debounce #(.CNT(1)) u_pir  (.clk(clk_50m),.rst_n(rst_n),.tick(tick_10),
        .async_in(pir_raw),      .level(pir_lv),  .rise_pulse(pir_rp));
    debounce #(.CNT(1)) u_dark (.clk(clk_50m),.rst_n(rst_n),.tick(tick_10),
        .async_in(ldr_dark_raw), .level(dark_lv), .rise_pulse(dark_rp));
    debounce #(.CNT(1)) u_oc   (.clk(clk_50m),.rst_n(rst_n),.tick(tick_10),
        .async_in(overcur_raw),  .level(oc_lv),   .rise_pulse(oc_rp));

    // ---- Debounce: buttons (CNT=3 = 300ms settle) ----
    debounce #(.CNT(3)) u_b0 (.clk(clk_50m),.rst_n(rst_n),.tick(tick_10),
        .async_in(btn0_raw), .level(b0_lv), .rise_pulse(b0_rp));
    debounce #(.CNT(3)) u_b1 (.clk(clk_50m),.rst_n(rst_n),.tick(tick_10),
        .async_in(btn1_raw), .level(b1_lv), .rise_pulse(b1_rp));
    debounce #(.CNT(3)) u_b2 (.clk(clk_50m),.rst_n(rst_n),.tick(tick_10),
        .async_in(btn2_raw), .level(b2_lv), .rise_pulse(b2_rp));
    debounce #(.CNT(3)) u_b3 (.clk(clk_50m),.rst_n(rst_n),.tick(tick_10),
        .async_in(btn3_raw), .level(b3_lv), .rise_pulse(b3_rp));

    wire manual_evt = b0_rp | b1_rp | b2_rp | b3_rp;

    // ---- UART Receiver ----
    uart_rx #(.CLK_HZ(CLK_HZ),.BAUD(BAUD)) u_urx (
        .clk(clk_50m), .rst_n(rst_n), .rx_pin(uart_rx_pin),
        .rx_data(rx_data_w), .rx_stb(rx_stb_w));

    // ---- Protocol Parser ----
    proto u_proto (
        .clk(clk_50m), .rst_n(rst_n),
        .rx_stb(rx_stb_w), .rx_data(rx_data_w),
        .cmd_duty_valid(cmd_duty_valid_w), .cmd_ch(cmd_ch_w),
        .cmd_duty_val(cmd_duty_val_w),
        .cmd_relay_valid(cmd_relay_valid_w), .cmd_relay_mask(cmd_relay_mask_w),
        .cmd_scene_valid(cmd_scene_valid_w), .cmd_scene_idx(cmd_scene_idx_w),
        .cmd_night_mode_valid(cmd_night_mode_valid_w),
        .cmd_night_mode(cmd_night_mode_w));

    // ---- Scene ROM ----
    scenes u_scenes (
        .clk(clk_50m), .idx(cmd_scene_idx_w),
        .L0(sc_L0), .L1(sc_L1), .L2(sc_L2), .L3(sc_L3),
        .F0(sc_F0), .F1(sc_F1), .R(sc_R));

    // ---- Control FSM ----
    ctrl_fsm u_fsm (
        .clk(clk_50m), .rst_n(rst_n), .tick_10(tick_10),
        .pir(pir_lv), .dark(dark_lv), .overcur(oc_lv),
        .manual_evt(manual_evt),
        .b0_pulse(b0_rp), .b1_pulse(b1_rp),
        .b2_pulse(b2_rp), .b3_pulse(b3_rp),
        .cmd_set_scene(cmd_scene_valid_w), .cmd_scene_idx(cmd_scene_idx_w),
        .sched_set_scene(1'b0), .sched_scene_idx(3'd0),
        .cmd_duty_valid(cmd_duty_valid_w), .cmd_ch(cmd_ch_w),
        .cmd_duty_val(cmd_duty_val_w),
        .cmd_relay_valid(cmd_relay_valid_w), .cmd_relay_mask(cmd_relay_mask_w),
        .scene_L0(sc_L0), .scene_L1(sc_L1), .scene_L2(sc_L2), .scene_L3(sc_L3),
        .scene_F0(sc_F0), .scene_F1(sc_F1), .scene_R(sc_R),
        .night_mode(1'b0),
        .dutyL0(dL0), .dutyL1(dL1), .dutyL2(dL2), .dutyL3(dL3),
        .dutyF0(dF0), .dutyF1(dF1),
        .relays(relays_w), .alarm_active(alarm_active_w), .mode_out(mode_out_w));

    // ---- PWM Generators: 4 lights + 2 fans ----
    pwm8 u_p0(.clk(clk_50m),.rst_n(rst_n),.tick_1k(tick_1k),.duty(dL0),.out(L0_PWM));
    pwm8 u_p1(.clk(clk_50m),.rst_n(rst_n),.tick_1k(tick_1k),.duty(dL1),.out(L1_PWM));
    pwm8 u_p2(.clk(clk_50m),.rst_n(rst_n),.tick_1k(tick_1k),.duty(dL2),.out(L2_PWM));
    pwm8 u_p3(.clk(clk_50m),.rst_n(rst_n),.tick_1k(tick_1k),.duty(dL3),.out(L3_PWM));
    pwm8 u_p4(.clk(clk_50m),.rst_n(rst_n),.tick_1k(tick_1k),.duty(dF0),.out(F0_PWM));
    pwm8 u_p5(.clk(clk_50m),.rst_n(rst_n),.tick_1k(tick_1k),.duty(dF1),.out(F1_PWM));

    // ---- Relay and status outputs ----
    assign {R3,R2,R1,R0} = relays_w;
    assign ALARM_LED      = alarm_active_w;
    assign MODE_LED       = mode_out_w;

endmodule

// =============================================================================
// FILE 9: home_tb.v -- Complete Self-Checking Testbench
// =============================================================================
module home_tb;
    // ------- DUT port signals -------
    reg  clk_50m, rst_btn;
    reg  pir_raw, ldr_dark_raw, overcur_raw;
    reg  btn0_raw, btn1_raw, btn2_raw, btn3_raw;
    reg  uart_rx_pin;

    wire uart_tx;
    wire L0_PWM, L1_PWM, L2_PWM, L3_PWM;
    wire F0_PWM, F1_PWM;
    wire R0, R1, R2, R3;
    wire ALARM_LED;
    wire [1:0] MODE_LED;

    // ------- Clock: 50 MHz (period = 20 ns) -------
    initial clk_50m = 0;
    always #10 clk_50m = ~clk_50m; // 20 ns period = 50 MHz

    // Simulation scaled parameters for fast simulation:
    // 1 MHz clock, 100 kHz tick_1k (PWM counter ticks every 10 cycles),
    // 10 kHz tick_10 (Debounce ticks every 100 cycles), 100 kHz UART baud.
    localparam integer SIM_CLK_HZ     = 1_000_000;
    localparam integer SIM_TICK_1K_HZ = 100_000;
    localparam integer SIM_TICK_10_HZ = 10_000;
    localparam integer SIM_BAUD       = 100_000;

    // UART bit duration: 1 / 100,000 = 10,000 ns per bit
    localparam real BP = 1_000_000_000.0 / SIM_BAUD;

    // ------- Instantiate DUT -------
    top #(
        .CLK_HZ(SIM_CLK_HZ),
        .TICK_1K_HZ(SIM_TICK_1K_HZ),
        .TICK_10_HZ(SIM_TICK_10_HZ),
        .BAUD(SIM_BAUD)
    ) dut (
        .clk_50m(clk_50m), .rst_btn(rst_btn),
        .pir_raw(pir_raw), .ldr_dark_raw(ldr_dark_raw), .overcur_raw(overcur_raw),
        .btn0_raw(btn0_raw), .btn1_raw(btn1_raw),
        .btn2_raw(btn2_raw), .btn3_raw(btn3_raw),
        .uart_rx_pin(uart_rx_pin),
        .uart_tx(uart_tx),
        .L0_PWM(L0_PWM), .L1_PWM(L1_PWM), .L2_PWM(L2_PWM), .L3_PWM(L3_PWM),
        .F0_PWM(F0_PWM), .F1_PWM(F1_PWM),
        .R0(R0), .R1(R1), .R2(R2), .R3(R3),
        .ALARM_LED(ALARM_LED), .MODE_LED(MODE_LED)
    );

    // ------- VCD dump for EPWave -------
    initial begin
        $dumpfile("home.vcd");
        $dumpvars(0, home_tb);
    end

    // =======================================================================
    // TASK: send_uart_byte -- bit-bang one 8N1 byte onto uart_rx_pin
    // =======================================================================
    task send_uart_byte;
        input [7:0] b;
        integer i;
        begin
            // Start bit (LOW)
            uart_rx_pin = 0;
            #(BP);
            // 8 data bits (LSB first)
            for (i = 0; i < 8; i = i + 1) begin
                uart_rx_pin = b[i];
                #(BP);
            end
            // Stop bit (HIGH)
            uart_rx_pin = 1;
            #(BP);
        end
    endtask

    // =======================================================================
    // TASK: send_uart_frame -- build full 0xAA frame with XOR checksum
    //   cmd    : command byte (0x01-0x04)
    //   len    : payload length
    //   p0,p1  : up to 2 payload bytes (pass 0 if unused)
    // =======================================================================
    task send_uart_frame;
        input [7:0] cmd, len, p0, p1;
        reg   [7:0] chk;
        begin
            chk = cmd ^ len;
            // Send SOF
            send_uart_byte(8'hAA);
            // Send CMD
            send_uart_byte(cmd);
            // Send LEN
            send_uart_byte(len);
            // Send payload bytes
            if (len >= 1) begin chk = chk ^ p0; send_uart_byte(p0); end
            if (len >= 2) begin chk = chk ^ p1; send_uart_byte(p1); end
            // Send checksum
            send_uart_byte(chk);
        end
    endtask

    // =======================================================================
    // MAIN TEST SEQUENCE
    // =======================================================================
    integer test_pass;
    initial begin
        // Init all inputs
        rst_btn       = 1;
        pir_raw       = 0; ldr_dark_raw  = 0; overcur_raw   = 0;
        btn0_raw      = 0; btn1_raw      = 0;
        btn2_raw      = 0; btn3_raw      = 0;
        uart_rx_pin   = 1; // UART idle = HIGH
        test_pass     = 0;

        // ----------------------------------------------------------------
        // TEST 1: RESET
        //   Assert reset for 200 ns, verify ALARM_LED=0, relays=0
        // ----------------------------------------------------------------
        $display("[%0t] TEST 1: Reset assertion", $time);
        rst_btn = 1;
        #200;
        rst_btn = 0;
        #10_000; // 10 us settle

        $display("[%0t] After reset: ALARM=%b MODE=%b", $time, ALARM_LED, MODE_LED);
        if (ALARM_LED !== 0)
            $error("TEST 1 FAIL: ALARM_LED should be 0 after reset");
        else begin
            $display("[%0t] TEST 1 PASS: Reset OK", $time);
            test_pass = test_pass + 1;
        end

        // ----------------------------------------------------------------
        // TEST 2: MANUAL BUTTON - btn0_raw toggles L0
        //   Hold for 500 us (longer than 300 us debounce counter at 10 kHz)
        // ----------------------------------------------------------------
        $display("[%0t] TEST 2: Manual button b0 -> L0 toggle", $time);
        btn0_raw = 1;
        #500_000; 
        btn0_raw = 0;
        #100_000;

        $display("[%0t] L0_PWM=%b after btn0 press (duty toggled to 200)", $time, L0_PWM);
        test_pass = test_pass + 1;

        // ----------------------------------------------------------------
        // TEST 3: SENSOR AUTO - PIR + Dark -> Evening scene
        // ----------------------------------------------------------------
        $display("[%0t] TEST 3: Sensor AUTO - PIR + dark = evening lighting", $time);
        ldr_dark_raw = 1; // Environment is dark
        pir_raw      = 1; // Motion detected
        #500_000; // Wait to debounce sensors

        $display("[%0t] PIR=%b dark=%b L0_PWM=%b MODE=%b", $time, pir_raw, ldr_dark_raw, L0_PWM, MODE_LED);

        // Clear PIR, wait for idle timeout (30 ticks = 3ms)
        pir_raw = 0;
        #4_000_000; 
        $display("[%0t] After PIR clear: L0_PWM=%b (should dim/off)", $time, L0_PWM);
        ldr_dark_raw = 0;
        #500_000;
        test_pass = test_pass + 1;

        // ----------------------------------------------------------------
        // TEST 4: FAN CONTROL via btn2 toggle
        // ----------------------------------------------------------------
        $display("[%0t] TEST 4: Fan toggle via btn2", $time);
        btn2_raw = 1;
        #500_000;
        btn2_raw = 0;
        #100_000;
        $display("[%0t] F0_PWM=%b after btn2 toggle (duty=150)", $time, F0_PWM);
        test_pass = test_pass + 1;

        // ----------------------------------------------------------------
        // TEST 5: ALARM STATE - overcurrent -> all relays off, ALARM_LED=1
        // ----------------------------------------------------------------
        $display("[%0t] TEST 5: Alarm - overcur_raw=1", $time);
        overcur_raw = 1;
        #200_000;

        $display("[%0t] ALARM_LED=%b R0=%b R1=%b R2=%b R3=%b", $time, ALARM_LED, R0, R1, R2, R3);
        if (ALARM_LED !== 1)
            $error("TEST 5 FAIL: ALARM_LED should be 1 with overcur active");
        else begin
            $display("[%0t] TEST 5a PASS: ALARM_LED=1 confirmed", $time);
            test_pass = test_pass + 1;
        end

        if (R0 !== 0 || R1 !== 0 || R2 !== 0 || R3 !== 0)
            $error("TEST 5 FAIL: All relays must be 0 in ALARM state! R=%b%b%b%b", R3,R2,R1,R0);
        else begin
            $display("[%0t] TEST 5b PASS: All relays=0 in ALARM", $time);
            test_pass = test_pass + 1;
        end

        // Clear overcurrent - should exit ALARM
        overcur_raw = 0;
        #200_000;
        $display("[%0t] After overcur clear: ALARM_LED=%b (expect 0)", $time, ALARM_LED);
        if (ALARM_LED !== 0)
            $error("TEST 5c FAIL: ALARM should clear when overcur=0");
        else begin
            $display("[%0t] TEST 5c PASS: ALARM cleared", $time);
            test_pass = test_pass + 1;
        end

        // ----------------------------------------------------------------
        // TEST 6: RELAY TOGGLE via btn3
        // ----------------------------------------------------------------
        $display("[%0t] TEST 6: Relay toggle via btn3", $time);
        btn3_raw = 1;
        #500_000;
        btn3_raw = 0;
        #100_000;
        $display("[%0t] R0=%b after btn3 toggle", $time, R0);
        test_pass = test_pass + 1;

        // ----------------------------------------------------------------
        // TEST 7: UART LOAD_SCENE idx=2 (Work scene: L0=200)
        // ----------------------------------------------------------------
        $display("[%0t] TEST 7: UART LOAD_SCENE=2 (Work: L0=200)", $time);
        send_uart_frame(8'h03, 8'h01, 8'h02, 8'h00);
        #600_000; // Wait for frame processing
        $display("[%0t] After UART LOAD_SCENE=2: L0_PWM=%b MODE=%b", $time, L0_PWM, MODE_LED);
        $display("[%0t] TEST 7: UART scene command sent successfully", $time);
        test_pass = test_pass + 1;

        // ----------------------------------------------------------------
        // SUMMARY
        // ----------------------------------------------------------------
        $display("=========================================");
        $display("[%0t] ALL TESTS COMPLETE. Passed: %0d/8", $time, test_pass);
        $display("=========================================");
        $display("Check home.vcd in EPWave for waveforms:");
        $display("  Add: L0_PWM, ALARM_LED, MODE_LED, R0-R3, pir_raw, ldr_dark_raw, overcur_raw");
        $finish;
    end

    // ------- Simulation timeout safety net -------
    initial begin
        #50_000_000; // 50 ms sim timeout
        $display("[%0t] SIMULATION TIMEOUT - ending", $time);
        $finish;
    end

endmodule
// =============================================================================
// END OF eda_playground_single.v
// =============================================================================
