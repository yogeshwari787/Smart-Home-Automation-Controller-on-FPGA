// =============================================================================
// Module      : debounce
// Description : Button/sensor debouncer with 2-FF synchronizer.
//               Eliminates mechanical switch bounce and synchronizes
//               asynchronous inputs to the system clock domain.
//               Also detects 0→1 rising edges as a single-cycle pulse.
// Author      : Student
// Date        : 2025-01-01
// =============================================================================
//
// HOW IT WORKS:
//   Stage 1 — 2-FF Synchronizer:
//     Two flip-flops (s1, s2) synchronize the async input to avoid
//     metastability. s1 captures the raw input, s2 re-captures s1.
//
//   Stage 2 — Stability Counter:
//     A counter increments on every 'tick' pulse when s2 differs from the
//     stable output. When s2 == stable, the counter resets to zero.
//     When the counter reaches CNT, the stable output is updated to match s2.
//
//   Stage 3 — Edge Detection:
//     A registered copy of level is kept (level_prev). rise_pulse fires
//     for one clock cycle when level transitions from 0 to 1.
//
// TIMING EXAMPLE (with tick_10 at 10 Hz, CNT=5):
//   Button must be stable for 5 × 100ms = 500ms before accepted.
//   For sensors (CNT=1): 1 × 100ms = 100ms.
//
// =============================================================================

`timescale 1ns / 1ps

module debounce #(
    parameter CNT = 5  // Number of stable ticks required before accepting input
)(
    input  wire clk,       // System clock
    input  wire rst_n,     // Active-low asynchronous reset
    input  wire tick,      // Slow tick from clk_en (e.g. 10 Hz for buttons)
    input  wire async_in,  // Raw asynchronous input (button or sensor)
    output reg  level,     // Debounced, stable output level
    output reg  rise_pulse // Single-cycle HIGH pulse on 0→1 transition of level
);

    // -------------------------------------------------------------------------
    // 2-FF Synchronizer registers
    //   s1: First stage — captures async_in on every clock edge
    //   s2: Second stage — re-captures s1, now metastability-safe
    // -------------------------------------------------------------------------
    reg s1, s2;

    // -------------------------------------------------------------------------
    // stable: The last accepted stable value (used as comparison for counter)
    // -------------------------------------------------------------------------
    reg stable;

    // -------------------------------------------------------------------------
    // cnt: Counter tracking how many consecutive ticks s2 == new candidate
    //   Width is $clog2(CNT+1) to hold values 0..CNT
    // -------------------------------------------------------------------------
    reg [$clog2(CNT+1)-1:0] cnt_r;

    // -------------------------------------------------------------------------
    // level_prev: Previous cycle's level value for edge detection
    // -------------------------------------------------------------------------
    reg level_prev;

    // -------------------------------------------------------------------------
    // Sequential block: 2-FF synchronizer
    //   Both flip-flops update on every rising clock edge.
    //   Asynchronous reset forces both to 0 to avoid spurious pulses at startup.
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s1 <= 1'b0; // Clear first stage on reset
            s2 <= 1'b0; // Clear second stage on reset
        end else begin
            s1 <= async_in; // Capture raw input (may be metastable)
            s2 <= s1;        // Re-capture — now resolved, metastability-safe
        end
    end

    // -------------------------------------------------------------------------
    // Sequential block: debounce counter and stable-output update
    //   Only runs logic on tick pulses to implement time-based filtering.
    //   If s2 matches current stable value → input is back to known state, reset counter.
    //   If s2 differs from stable → possible new state, start/continue counting.
    //   When counter saturates at CNT → accept new state, update stable and level.
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stable <= 1'b0;                    // Reset stable state
            cnt_r  <= {$clog2(CNT+1){1'b0}}; // Reset counter
            level  <= 1'b0;                    // Reset output level
        end else if (tick) begin               // Only act on tick pulses
            if (s2 == stable) begin
                // Input matches current stable value: reset counter
                cnt_r <= {$clog2(CNT+1){1'b0}};
            end else begin
                // Input differs from stable: count stable ticks
                if (cnt_r == CNT[$clog2(CNT+1)-1:0] - 1) begin
                    // Counter reached threshold: accept new input value
                    stable <= s2;  // Update stable reference
                    level  <= s2;  // Update output
                    cnt_r  <= {$clog2(CNT+1){1'b0}}; // Reset counter
                end else begin
                    // Still counting, keep incrementing
                    cnt_r <= cnt_r + 1'b1;
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Sequential block: rising-edge pulse detection
    //   level_prev holds the previous cycle's level.
    //   rise_pulse = level & ~level_prev (detects 0→1 transition).
    //   This fires for exactly one clock cycle.
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            level_prev <= 1'b0; // Clear history on reset
            rise_pulse <= 1'b0; // Clear pulse output
        end else begin
            level_prev <= level;                    // Register current level
            rise_pulse <= level & ~level_prev;       // High only on rising edge
        end
    end

endmodule
// =============================================================================
// END OF debounce.v
// =============================================================================
