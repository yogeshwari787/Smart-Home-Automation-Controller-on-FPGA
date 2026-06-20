// =============================================================================
// Module      : clk_en
// Description : Parameterizable clock-enable tick generator.
//               Produces a single-cycle HIGH pulse (tick) at TICK_HZ rate
//               derived from an input clock running at CLK_HZ.
// Author      : Student
// Date        : 2025-01-01
// =============================================================================
//
// HOW IT WORKS:
//   We divide CLK_HZ by TICK_HZ to get the number of clock cycles per tick.
//   A counter counts from 0 up to (DIVIDE-1), then resets.
//   The tick output goes HIGH for exactly one clock cycle when the counter
//   reaches (DIVIDE-1), then returns LOW the next cycle.
//
// EXAMPLE INSTANTIATIONS:
//
//   // 1 kHz tick for PWM counter (1000 ticks per second)
//   clk_en #(
//       .CLK_HZ  (50_000_000),
//       .TICK_HZ (1_000)
//   ) u_tick_1k (
//       .clk   (clk),
//       .rst_n (rst_n),
//       .tick  (tick_1k)
//   );
//
//   // 10 Hz tick for debounce and scheduler (10 ticks per second)
//   clk_en #(
//       .CLK_HZ  (50_000_000),
//       .TICK_HZ (10)
//   ) u_tick_10 (
//       .clk   (clk),
//       .rst_n (rst_n),
//       .tick  (tick_10)
//   );
//
// =============================================================================

`timescale 1ns / 1ps

module clk_en #(
    parameter CLK_HZ  = 50_000_000, // Input clock frequency in Hz
    parameter TICK_HZ = 1_000        // Desired tick frequency in Hz
)(
    input  wire clk,   // System clock input
    input  wire rst_n, // Active-low synchronous reset
    output reg  tick   // Single-cycle HIGH pulse at TICK_HZ rate
);

    // -------------------------------------------------------------------------
    // DIVIDE: Number of input clock cycles per output tick.
    //   e.g. 50,000,000 / 1,000 = 50,000 cycles per tick
    // -------------------------------------------------------------------------
    localparam integer DIVIDE = CLK_HZ / TICK_HZ;

    // -------------------------------------------------------------------------
    // WIDTH: Bit-width of the counter.
    //   $clog2(DIVIDE) gives the minimum number of bits needed to hold DIVIDE.
    //   e.g. $clog2(50000) = 16 bits
    // -------------------------------------------------------------------------
    localparam integer WIDTH = $clog2(DIVIDE);

    // -------------------------------------------------------------------------
    // cnt: The free-running counter.
    //   Counts from 0 to DIVIDE-1, then wraps back to 0.
    // -------------------------------------------------------------------------
    reg [WIDTH-1:0] cnt;

    // -------------------------------------------------------------------------
    // Sequential block: counter and tick logic
    //   On every rising clock edge:
    //     - If reset is asserted (rst_n=0): clear counter and tick
    //     - If counter reaches DIVIDE-1: reset to 0 and assert tick
    //     - Otherwise: increment counter and deassert tick
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            // Synchronous active-low reset: clear everything
            cnt  <= {WIDTH{1'b0}}; // Clear counter to all zeros
            tick <= 1'b0;           // Deassert tick
        end else begin
            if (cnt == WIDTH[0] ? (DIVIDE[0] ? DIVIDE-1 : DIVIDE-1) : DIVIDE-1) begin
                // Counter has reached terminal count; generate tick pulse
                cnt  <= {WIDTH{1'b0}}; // Reset counter to zero
                tick <= 1'b1;           // Assert tick for this one cycle
            end else begin
                // Still counting; no tick this cycle
                cnt  <= cnt + {{WIDTH-1{1'b0}}, 1'b1}; // Increment counter by 1
                tick <= 1'b0;                             // Deassert tick
            end
        end
    end

endmodule
// =============================================================================
// END OF clk_en.v
// =============================================================================
