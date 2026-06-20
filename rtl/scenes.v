// =============================================================================
// Module      : scenes
// Description : Combinational scene ROM with 8 preset lighting/fan/relay
//               configurations. Synthesizes to BRAM or LUT ROM in Vivado.
//               Used by ctrl_fsm to load pre-defined home automation scenes.
// Author      : Student
// Date        : 2025-01-01
// =============================================================================
//
// SCENE TABLE:
//   Idx | Name     | L0  | L1  | L2  | L3  | F0  | F1  | R
//   ----+----------+-----+-----+-----+-----+-----+-----+------
//    0  | ALL OFF  |  0  |  0  |  0  |  0  |  0  |  0  | 0000
//    1  | Evening  | 40  | 20  | 10  |  0  |  0  |  0  | 0001
//    2  | Work     |200  |180  |  0  |  0  | 80  |  0  | 0010
//    3  | Night    | 10  |  0  |  0  | 10  |  0  |  0  | 0000
//    4  | Movie    |  5  |  0  |  0  | 30  | 40  |  0  | 0100
//    5  | Morning  |255  |200  |150  |100  |120  | 60  | 1111
//    6  | Security |255  |255  |255  |255  |  0  |  0  | 0000
//    7  | Custom   |128  | 64  | 32  | 16  |100  | 50  | 1010
//
// R is a 4-bit relay mask: R[3]=socket3 ... R[0]=socket0
//
// =============================================================================

`timescale 1ns / 1ps

module scenes (
    input  wire       clk,  // Clock (registered output for BRAM compatibility)
    input  wire [2:0] idx,  // Scene index 0..7

    // Light channel duty cycles (8-bit PWM values, 0=off, 255=full)
    output reg [7:0] L0,  // Light channel 0 duty
    output reg [7:0] L1,  // Light channel 1 duty
    output reg [7:0] L2,  // Light channel 2 duty
    output reg [7:0] L3,  // Light channel 3 duty

    // Fan channel duty cycles (8-bit PWM values)
    output reg [7:0] F0,  // Fan channel 0 duty
    output reg [7:0] F1,  // Fan channel 1 duty

    // Relay mask (4 bits, one per relay socket)
    output reg [3:0] R    // Relay mask: R[0]=R0, R[1]=R1, R[2]=R2, R[3]=R3
);

    // -------------------------------------------------------------------------
    // Registered combinational block: Scene ROM
    //   Clocked to allow synthesis as BRAM.
    //   Each case maps scene index to preset values.
    //   The 'default' case sets all outputs to zero for safety.
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        case (idx)
            // ------------------------------------------------------------------
            // Scene 0: ALL OFF
            //   Everything powered down. Safe default state.
            // ------------------------------------------------------------------
            3'd0: begin
                L0 <= 8'd0;  L1 <= 8'd0;  L2 <= 8'd0;  L3 <= 8'd0;
                F0 <= 8'd0;  F1 <= 8'd0;
                R  <= 4'b0000;
            end

            // ------------------------------------------------------------------
            // Scene 1: EVENING
            //   Warm, dim lighting. No fans. Socket 0 on (floor lamp).
            // ------------------------------------------------------------------
            3'd1: begin
                L0 <= 8'd40;  L1 <= 8'd20;  L2 <= 8'd10;  L3 <= 8'd0;
                F0 <= 8'd0;   F1 <= 8'd0;
                R  <= 4'b0001; // Socket 0 ON
            end

            // ------------------------------------------------------------------
            // Scene 2: WORK
            //   Bright lights for productivity. Fan 0 on for comfort.
            //   Socket 1 on (desk charger/monitor).
            // ------------------------------------------------------------------
            3'd2: begin
                L0 <= 8'd200; L1 <= 8'd180; L2 <= 8'd0;   L3 <= 8'd0;
                F0 <= 8'd80;  F1 <= 8'd0;
                R  <= 4'b0010; // Socket 1 ON
            end

            // ------------------------------------------------------------------
            // Scene 3: NIGHT
            //   Very dim ambient lighting. No fans. No sockets.
            // ------------------------------------------------------------------
            3'd3: begin
                L0 <= 8'd10;  L1 <= 8'd0;   L2 <= 8'd0;   L3 <= 8'd10;
                F0 <= 8'd0;   F1 <= 8'd0;
                R  <= 4'b0000; // All sockets OFF
            end

            // ------------------------------------------------------------------
            // Scene 4: MOVIE
            //   Dim front light. Low backlight (L3). Low fan hum.
            //   Socket 2 on (TV/projector).
            // ------------------------------------------------------------------
            3'd4: begin
                L0 <= 8'd5;   L1 <= 8'd0;   L2 <= 8'd0;   L3 <= 8'd30;
                F0 <= 8'd40;  F1 <= 8'd0;
                R  <= 4'b0100; // Socket 2 ON (TV)
            end

            // ------------------------------------------------------------------
            // Scene 5: MORNING
            //   Full brightness to wake up. Both fans running. All sockets on.
            // ------------------------------------------------------------------
            3'd5: begin
                L0 <= 8'd255; L1 <= 8'd200; L2 <= 8'd150; L3 <= 8'd100;
                F0 <= 8'd120; F1 <= 8'd60;
                R  <= 4'b1111; // All sockets ON
            end

            // ------------------------------------------------------------------
            // Scene 6: SECURITY
            //   All lights at maximum for visibility/deterrence.
            //   No fans, no sockets (minimize fire risk).
            // ------------------------------------------------------------------
            3'd6: begin
                L0 <= 8'd255; L1 <= 8'd255; L2 <= 8'd255; L3 <= 8'd255;
                F0 <= 8'd0;   F1 <= 8'd0;
                R  <= 4'b0000; // All sockets OFF for safety
            end

            // ------------------------------------------------------------------
            // Scene 7: CUSTOM
            //   User-defined custom scene. Moderate mixed setting.
            // ------------------------------------------------------------------
            3'd7: begin
                L0 <= 8'd128; L1 <= 8'd64;  L2 <= 8'd32;  L3 <= 8'd16;
                F0 <= 8'd100; F1 <= 8'd50;
                R  <= 4'b1010; // Sockets 1 and 3 ON
            end

            // ------------------------------------------------------------------
            // Default: Safety fallback -- all outputs off
            //   Should never occur with 3-bit index, but good practice.
            // ------------------------------------------------------------------
            default: begin
                L0 <= 8'd0;  L1 <= 8'd0;  L2 <= 8'd0;  L3 <= 8'd0;
                F0 <= 8'd0;  F1 <= 8'd0;
                R  <= 4'b0000;
            end
        endcase
    end

endmodule
// =============================================================================
// END OF scenes.v
// =============================================================================
