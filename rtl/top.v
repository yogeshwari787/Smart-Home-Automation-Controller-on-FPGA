// =============================================================================
// FILE: rtl/top.v  -- Top-Level Integration
// Author: Student
// Date: 2026-06-20
// Description: Integrates FSM, clocks, debouncers, UART, and PWM blocks.
// =============================================================================
`timescale 1ns / 1ps
module top #(
    parameter integer CLK_HZ     = 50_000_000,
    parameter integer TICK_1K_HZ = 1_000,
    parameter integer TICK_10_HZ = 10,
    parameter integer BAUD       = 115_200
)(
    input  wire       clk_50m,      // 50 MHz clock (W5)
    input  wire       rst_btn,      // Reset button active-HIGH (C12)
    input  wire       pir_raw,      // PIR sensor (SW0)
    input  wire       ldr_dark_raw, // LDR dark (SW1)
    input  wire       overcur_raw,  // Overcurrent (SW2)
    input  wire       btn0_raw,     // Button 0 (BTNU)
    input  wire       btn1_raw,     // Button 1 (BTNL)
    input  wire       btn2_raw,     // Button 2 (BTNR)
    input  wire       btn3_raw,     // Button 3 (BTND)
    input  wire       uart_rx_pin,  // UART RX (B18)
    output wire       uart_tx,      // UART TX (A18) - tied HIGH
    output wire       L0_PWM, L1_PWM, L2_PWM, L3_PWM, // Lights JA1-JA4
    output wire       F0_PWM, F1_PWM,                   // Fans JA5-JA6
    output wire       R0, R1, R2, R3,                   // Relays LED0-LED3
    output wire       ALARM_LED,    // Alarm LED15
    output wire [1:0] MODE_LED      // Mode LED14-LED13
);
    wire rst_n = ~rst_btn;
    wire tick_1k, tick_10;
    wire pir_lv, pir_rp, dark_lv, dark_rp, oc_lv, oc_rp;
    wire b0_lv, b0_rp, b1_lv, b1_rp, b2_lv, b2_rp, b3_lv, b3_rp;
    wire manual_evt = b0_rp | b1_rp | b2_rp | b3_rp;
    wire [7:0] rx_data_w;
    wire rx_stb_w;
    wire cmd_duty_valid_w, cmd_relay_valid_w, cmd_scene_valid_w;
    wire cmd_night_mode_valid_w, cmd_night_mode_w;
    wire [3:0] cmd_ch_w, cmd_relay_mask_w;
    wire [7:0] cmd_duty_val_w;
    wire [2:0] cmd_scene_idx_w;
    wire [7:0] sc_L0, sc_L1, sc_L2, sc_L3, sc_F0, sc_F1;
    wire [3:0] sc_R;
    wire [7:0] dL0, dL1, dL2, dL3, dF0, dF1;
    wire [3:0] relays_w;
    wire alarm_active_w;
    wire [1:0] mode_out_w;

    assign uart_tx = 1'b1;

    clk_en #(.CLK_HZ(CLK_HZ), .TICK_HZ(TICK_1K_HZ)) u_ck1k (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_1k)
    );
    
    clk_en #(.CLK_HZ(CLK_HZ), .TICK_HZ(TICK_10_HZ)) u_ck10 (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_10)
    );

    debounce #(.CNT(1)) u_pir (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_10),
        .async_in(pir_raw),
        .level(pir_lv),
        .rise_pulse(pir_rp)
    );
    
    debounce #(.CNT(1)) u_dark (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_10),
        .async_in(ldr_dark_raw),
        .level(dark_lv),
        .rise_pulse(dark_rp)
    );
    
    debounce #(.CNT(1)) u_oc (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_10),
        .async_in(overcur_raw),
        .level(oc_lv),
        .rise_pulse(oc_rp)
    );
    
    debounce #(.CNT(3)) u_b0 (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_10),
        .async_in(btn0_raw),
        .level(b0_lv),
        .rise_pulse(b0_rp)
    );
    
    debounce #(.CNT(3)) u_b1 (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_10),
        .async_in(btn1_raw),
        .level(b1_lv),
        .rise_pulse(b1_rp)
    );
    
    debounce #(.CNT(3)) u_b2 (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_10),
        .async_in(btn2_raw),
        .level(b2_lv),
        .rise_pulse(b2_rp)
    );
    
    debounce #(.CNT(3)) u_b3 (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_10),
        .async_in(btn3_raw),
        .level(b3_lv),
        .rise_pulse(b3_rp)
    );

    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_urx (
        .clk(clk_50m),
        .rst_n(rst_n),
        .rx_pin(uart_rx_pin),
        .rx_data(rx_data_w),
        .rx_stb(rx_stb_w)
    );

    proto u_proto (
        .clk(clk_50m),
        .rst_n(rst_n),
        .rx_stb(rx_stb_w),
        .rx_data(rx_data_w),
        .cmd_duty_valid(cmd_duty_valid_w),
        .cmd_ch(cmd_ch_w),
        .cmd_duty_val(cmd_duty_val_w),
        .cmd_relay_valid(cmd_relay_valid_w),
        .cmd_relay_mask(cmd_relay_mask_w),
        .cmd_scene_valid(cmd_scene_valid_w),
        .cmd_scene_idx(cmd_scene_idx_w),
        .cmd_night_mode_valid(cmd_night_mode_valid_w),
        .cmd_night_mode(cmd_night_mode_w)
    );

    scenes u_scenes (
        .clk(clk_50m),
        .idx(cmd_scene_idx_w),
        .L0(sc_L0), .L1(sc_L1), .L2(sc_L2), .L3(sc_L3),
        .F0(sc_F0), .F1(sc_F1),
        .R(sc_R)
    );

    ctrl_fsm u_fsm (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick_10(tick_10),
        .pir(pir_lv),
        .dark(dark_lv),
        .overcur(oc_lv),
        .manual_evt(manual_evt),
        .b0_pulse(b0_rp),
        .b1_pulse(b1_rp),
        .b2_pulse(b2_rp),
        .b3_pulse(b3_rp),
        .cmd_set_scene(cmd_scene_valid_w),
        .cmd_scene_idx(cmd_scene_idx_w),
        .sched_set_scene(1'b0),
        .sched_scene_idx(3'b0),
        .cmd_duty_valid(cmd_duty_valid_w),
        .cmd_ch(cmd_ch_w),
        .cmd_duty_val(cmd_duty_val_w),
        .cmd_relay_valid(cmd_relay_valid_w),
        .cmd_relay_mask(cmd_relay_mask_w),
        .scene_L0(sc_L0), .scene_L1(sc_L1), .scene_L2(sc_L2), .scene_L3(sc_L3),
        .scene_F0(sc_F0), .scene_F1(sc_F1), .scene_R(sc_R),
        .night_mode(1'b0),
        .dutyL0(dL0), .dutyL1(dL1), .dutyL2(dL2), .dutyL3(dL3),
        .dutyF0(dF0), .dutyF1(dF1),
        .relays(relays_w),
        .alarm_active(alarm_active_w),
        .mode_out(mode_out_w)
    );

    pwm8 u_p0(.clk(clk_50m), .rst_n(rst_n), .tick_1k(tick_1k), .duty(dL0), .out(L0_PWM));
    pwm8 u_p1(.clk(clk_50m), .rst_n(rst_n), .tick_1k(tick_1k), .duty(dL1), .out(L1_PWM));
    pwm8 u_p2(.clk(clk_50m), .rst_n(rst_n), .tick_1k(tick_1k), .duty(dL2), .out(L2_PWM));
    pwm8 u_p3(.clk(clk_50m), .rst_n(rst_n), .tick_1k(tick_1k), .duty(dL3), .out(L3_PWM));
    pwm8 u_p4(.clk(clk_50m), .rst_n(rst_n), .tick_1k(tick_1k), .duty(dF0), .out(F0_PWM));
    pwm8 u_p5(.clk(clk_50m), .rst_n(rst_n), .tick_1k(tick_1k), .duty(dF1), .out(F1_PWM));

    assign {R3, R2, R1, R0} = relays_w;
    assign ALARM_LED = alarm_active_w;
    assign MODE_LED  = mode_out_w;
endmodule
