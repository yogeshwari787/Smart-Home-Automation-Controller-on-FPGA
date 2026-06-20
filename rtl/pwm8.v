// =============================================================================
// Module      : pwm8
// Description : 8-bit Pulse Width Modulator.
//               Generates a PWM output whose duty cycle is set by the 8-bit
//               'duty' input. The PWM frequency is determined by tick_1k.
// Author      : Student
// Date        : 2025-01-01
// =============================================================================
//
// HOW IT WORKS:
//   An 8-bit counter (cnt) increments by 1 on every tick_1k pulse.
//   The counter wraps from 255 to 0 automatically (natural 8-bit overflow).
//   The output 'out' is HIGH when cnt < duty, LOW otherwise.
//
// PWM FREQUENCY CALCULATION:
//   tick_1k fires at 1000 Hz (once per millisecond).
//   The counter cycles through 256 values (0..255).
//   PWM period = 256 x (1/1000 Hz) = 256 ms => PWM frequency approx 3.9 Hz
//
// DUTY CYCLE:
//   duty = 0   => out always LOW  (0% duty)
//   duty = 128 => out HIGH 50% of the time (50% duty)
//   duty = 255 => out HIGH 255/256 approx 99.6%
//
// =============================================================================

`timescale 1ns / 1ps

module pwm8 (
    input  wire       clk,      // System clock (50 MHz)
    input  wire       rst_n,    // Active-low asynchronous reset
    input  wire       tick_1k,  // 1 kHz tick from clk_en -- advances PWM counter
    input  wire [7:0] duty,     // 8-bit duty cycle: 0=off, 255=max
    output reg        out       // PWM output signal
);

    // -------------------------------------------------------------------------
    // cnt: 8-bit free-running counter.
    //   Increments once per tick_1k pulse.
    //   Natural 8-bit overflow (255 -> 0) creates the PWM period.
    // -------------------------------------------------------------------------
    reg [7:0] cnt;

    // -------------------------------------------------------------------------
    // Sequential block: counter update
    //   On every rising clock edge:
    //     - If reset: clear counter
    //     - If tick_1k: increment counter (wraps at 255 -> 0 automatically)
    //     - Otherwise: hold counter value
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt <= 8'd0; // Reset counter to zero on async reset
        end else if (tick_1k) begin
            cnt <= cnt + 8'd1; // Increment on tick; wraps 255->0 naturally
        end
        // No else needed -- hold cnt when tick is low
    end

    // -------------------------------------------------------------------------
    // Combinational block: PWM comparator
    //   out is HIGH while counter is LESS THAN the duty value.
    //   This creates a pulse whose width equals 'duty' counts out of 256.
    // -------------------------------------------------------------------------
    always @(*) begin
        out = (cnt < duty) ? 1'b1 : 1'b0;
    end

endmodule
// =============================================================================
// END OF pwm8.v
// =============================================================================
