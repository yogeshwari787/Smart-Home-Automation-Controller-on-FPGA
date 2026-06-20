// =============================================================================
// FILE: rtl/proto.v  -- UART Protocol Parser
// Author: Student
// Date: 2026-06-20
// Description: Parses incoming UART frames for smart home commands
// =============================================================================
`timescale 1ns / 1ps
module proto (
    input  wire       clk,                  // System clock
    input  wire       rst_n,                // Active-low asynchronous reset
    input  wire       rx_stb,               // Strobe indicating new UART byte
    input  wire [7:0] rx_data,              // The UART byte received
    output reg        cmd_duty_valid,       // Pulsed when a duty cycle command is validated
    output reg  [3:0] cmd_ch,               // Target channel for duty cycle
    output reg  [7:0] cmd_duty_val,         // Target duty cycle value (0-255)
    output reg        cmd_relay_valid,      // Pulsed when a relay command is validated
    output reg  [3:0] cmd_relay_mask,       // Relay output state bitmask (R3-R0)
    output reg        cmd_scene_valid,      // Pulsed when a scene selection command is validated
    output reg  [2:0] cmd_scene_idx,        // Target scene index (0-7)
    output reg        cmd_night_mode_valid, // Pulsed when night mode configuration is validated
    output reg        cmd_night_mode        // Night mode state (1=ON, 0=OFF)
);
    // Frame Format: 0xAA <CMD> <LEN> <payload...> <XOR_CHK>
    localparam [7:0] SOF = 8'hAA;
    localparam [7:0] C_DT = 8'h01; // Duty cycle command
    localparam [7:0] C_RL = 8'h02; // Relay command
    localparam [7:0] C_SC = 8'h03; // Scene command
    localparam [7:0] C_NM = 8'h04; // Night mode command

    localparam ST_SOF = 3'd0;
    localparam ST_CMD = 3'd1;
    localparam ST_LEN = 3'd2;
    localparam ST_PAY = 3'd3;
    localparam ST_CHK = 3'd4;

    reg [2:0] state;
    reg [7:0] cmd_r, len_r, cnt_r, acc_r, buf0, buf1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= ST_SOF;
            cmd_r <= 8'd0;
            len_r <= 8'd0;
            cnt_r <= 8'd0;
            acc_r <= 8'd0;
            buf0  <= 8'd0;
            buf1  <= 8'd0;
            cmd_duty_valid       <= 1'b0;
            cmd_ch               <= 4'd0;
            cmd_duty_val         <= 8'd0;
            cmd_relay_valid      <= 1'b0;
            cmd_relay_mask       <= 4'd0;
            cmd_scene_valid      <= 1'b0;
            cmd_scene_idx        <= 3'd0;
            cmd_night_mode_valid <= 1'b0;
            cmd_night_mode       <= 1'b0;
        end else begin
            cmd_duty_valid       <= 1'b0;
            cmd_relay_valid      <= 1'b0;
            cmd_scene_valid      <= 1'b0;
            cmd_night_mode_valid <= 1'b0;
            
            if (rx_stb) begin
                case (state)
                    ST_SOF: begin
                        if (rx_data == SOF) begin
                            state <= ST_CMD;
                        end
                    end
                    ST_CMD: begin
                        if (rx_data == C_DT || rx_data == C_RL || rx_data == C_SC || rx_data == C_NM) begin
                            cmd_r <= rx_data;
                            acc_r <= rx_data;
                            state <= ST_LEN;
                        end else begin
                            state <= ST_SOF;
                        end
                    end
                    ST_LEN: begin
                        len_r <= rx_data;
                        acc_r <= acc_r ^ rx_data;
                        cnt_r <= 8'd0;
                        state <= (rx_data == 8'd0) ? ST_CHK : ST_PAY;
                    end
                    ST_PAY: begin
                        acc_r <= acc_r ^ rx_data;
                        if (cnt_r == 8'd0) buf0 <= rx_data;
                        if (cnt_r == 8'd1) buf1 <= rx_data;
                        cnt_r <= cnt_r + 1'b1;
                        if (cnt_r == len_r - 1'b1) begin
                            state <= ST_CHK;
                        end
                    end
                    ST_CHK: begin
                        if (rx_data == acc_r) begin
                            case (cmd_r)
                                C_DT: begin
                                    cmd_ch         <= buf0[3:0];
                                    cmd_duty_val   <= buf1;
                                    cmd_duty_valid <= 1'b1;
                                end
                                C_RL: begin
                                    cmd_relay_mask  <= buf0[3:0];
                                    cmd_relay_valid <= 1'b1;
                                end
                                C_SC: begin
                                    cmd_scene_idx   <= buf0[2:0];
                                    cmd_scene_valid <= 1'b1;
                                end
                                C_NM: begin
                                    cmd_night_mode       <= buf0[0];
                                    cmd_night_mode_valid <= 1'b1;
                                end
                                default: ;
                            endcase
                        end
                        state <= ST_SOF;
                    end
                    default: state <= ST_SOF;
                endcase
            end
        end
    end
endmodule
