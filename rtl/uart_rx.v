// =============================================================================
// Module      : uart_rx
// Description : UART receiver with 16x oversampling. Receives 8N1 serial data
//               at the configured baud rate and outputs a byte strobe when a
//               complete, valid byte is received.
// Author      : Student
// Date        : 2025-01-01
// =============================================================================
//
// PROTOCOL: 8N1
//   - 1 start bit (LOW)
//   - 8 data bits (LSB first)
//   - 1 stop bit (HIGH)
//   - No parity
//
// OVERSAMPLING:
//   The receiver samples the input 16 times per bit period.
//   The bit value is sampled at the 8th oversample (center of the bit).
//   This tolerates up to 6.25% clock/baud mismatch.
//
// BAUD DIVIDER:
//   SAMPLE_DIV = CLK_HZ / (BAUD * 16)
//   e.g. 50,000,000 / (115,200 * 16) = ~27
//
// STATE MACHINE:
//   IDLE  -> wait for falling edge (start bit)
//   START -> verify start bit is LOW at center (sample 8)
//   DATA  -> collect 8 data bits, sampling at center of each bit
//   STOP  -> verify stop bit is HIGH; output rx_data and rx_stb
//
// =============================================================================

`timescale 1ns / 1ps

module uart_rx #(
    parameter CLK_HZ = 50_000_000, // System clock frequency in Hz
    parameter BAUD   = 115_200      // UART baud rate in bits/second
)(
    input  wire       clk,     // System clock
    input  wire       rst_n,   // Active-low asynchronous reset
    input  wire       rx_pin,  // Serial data input (connect to UART RX pin)
    output reg  [7:0] rx_data, // Received byte output (valid when rx_stb=1)
    output reg        rx_stb   // Strobe: HIGH for one clock cycle when byte ready
);

    // -------------------------------------------------------------------------
    // BAUD RATE PARAMETERS
    //   SAMPLE_DIV: Clock cycles per oversample tick (16 ticks per bit)
    //   BIT_DIV:    Clock cycles per bit period (= SAMPLE_DIV * 16)
    // -------------------------------------------------------------------------
    localparam integer SAMPLE_DIV = CLK_HZ / (BAUD * 16); // Cycles per sample
    localparam integer CNT_W      = $clog2(SAMPLE_DIV);    // Counter width

    // -------------------------------------------------------------------------
    // FSM STATE ENCODING
    // -------------------------------------------------------------------------
    localparam [1:0] ST_IDLE  = 2'd0; // Waiting for start bit (falling edge)
    localparam [1:0] ST_START = 2'd1; // Verifying start bit
    localparam [1:0] ST_DATA  = 2'd2; // Receiving 8 data bits
    localparam [1:0] ST_STOP  = 2'd3; // Verifying stop bit and outputting byte

    // -------------------------------------------------------------------------
    // INTERNAL REGISTERS
    // -------------------------------------------------------------------------
    reg [1:0]       state;      // Current FSM state
    reg [CNT_W-1:0] clk_cnt;   // Divider counter for baud rate generation
    reg [3:0]       sample_cnt; // Oversample counter (0..15 per bit)
    reg [2:0]       bit_idx;    // Which data bit we are currently receiving (0..7)
    reg [7:0]       shift_reg;  // Shift register for incoming data bits

    // -------------------------------------------------------------------------
    // 2-FF synchronizer for rx_pin
    //   Prevents metastability on the async serial input
    // -------------------------------------------------------------------------
    reg rx_sync1, rx_sync2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_sync1 <= 1'b1; // UART idle = HIGH
            rx_sync2 <= 1'b1;
        end else begin
            rx_sync1 <= rx_pin;   // First FF: capture async input
            rx_sync2 <= rx_sync1; // Second FF: now metastability-safe
        end
    end

    // -------------------------------------------------------------------------
    // Baud-rate sample clock generation
    //   clk_cnt counts from 0 to SAMPLE_DIV-1, then resets.
    //   'baud_tick' fires for 1 cycle at BAUD*16 rate.
    // -------------------------------------------------------------------------
    reg baud_tick; // HIGH for 1 cycle at 16x baud rate

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            clk_cnt   <= {CNT_W{1'b0}};
            baud_tick <= 1'b0;
        end else begin
            if (clk_cnt == SAMPLE_DIV[CNT_W-1:0] - 1) begin
                clk_cnt   <= {CNT_W{1'b0}}; // Reset divider
                baud_tick <= 1'b1;            // Assert tick
            end else begin
                clk_cnt   <= clk_cnt + 1'b1; // Count up
                baud_tick <= 1'b0;            // Deassert tick
            end
        end
    end

    // -------------------------------------------------------------------------
    // Main UART receive state machine
    //   Runs only when baud_tick is asserted (16x baud rate).
    //   sample_cnt tracks position within the current bit period.
    //   At sample_cnt==7, we are at the center of the bit (optimal sample point).
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= ST_IDLE;
            sample_cnt <= 4'd0;
            bit_idx    <= 3'd0;
            shift_reg  <= 8'd0;
            rx_data    <= 8'd0;
            rx_stb     <= 1'b0;
        end else begin
            rx_stb <= 1'b0; // Default: deassert strobe each cycle

            case (state)
                // --------------------------------------------------------------
                // IDLE: Line must be HIGH (mark). Watch for falling edge (space).
                //   A LOW level on rx indicates the start of a start bit.
                // --------------------------------------------------------------
                ST_IDLE: begin
                    if (!rx_sync2) begin
                        // Falling edge detected: start bit beginning
                        sample_cnt <= 4'd0; // Reset sample counter
                        state      <= ST_START;
                    end
                end

                // --------------------------------------------------------------
                // START: Verify start bit is still LOW at center.
                //   We wait 8 oversamples to reach the center of the start bit.
                //   If still LOW: valid start bit, proceed to DATA.
                //   If HIGH: false alarm (noise), return to IDLE.
                // --------------------------------------------------------------
                ST_START: begin
                    if (baud_tick) begin
                        if (sample_cnt == 4'd7) begin
                            // Center of start bit reached
                            if (!rx_sync2) begin
                                // Valid start bit: begin receiving data
                                sample_cnt <= 4'd0;
                                bit_idx    <= 3'd0;
                                state      <= ST_DATA;
                            end else begin
                                // False start (glitch): go back to idle
                                state <= ST_IDLE;
                            end
                        end else begin
                            sample_cnt <= sample_cnt + 4'd1; // Count to center
                        end
                    end
                end

                // --------------------------------------------------------------
                // DATA: Collect 8 data bits (LSB first).
                //   Each bit is 16 oversamples wide.
                //   We sample at oversample 15 (end of each bit period) for
                //   simplicity; the bit_idx advances after 16 samples.
                // --------------------------------------------------------------
                ST_DATA: begin
                    if (baud_tick) begin
                        sample_cnt <= sample_cnt + 4'd1; // Count oversamples
                        if (sample_cnt == 4'd15) begin
                            // End of this bit period: sample the bit
                            // LSB received first: shift MSB right (bit_idx 0 = LSB)
                            shift_reg <= {rx_sync2, shift_reg[7:1]}; // Shift in from MSB
                            if (bit_idx == 3'd7) begin
                                // All 8 bits received: move to STOP
                                state <= ST_STOP;
                            end else begin
                                bit_idx <= bit_idx + 3'd1; // Next bit
                            end
                            sample_cnt <= 4'd0; // Reset sample counter for next bit
                        end
                    end
                end

                // --------------------------------------------------------------
                // STOP: Verify stop bit is HIGH (mark).
                //   Sample at center (oversample 7).
                //   If HIGH: valid frame; output byte and strobe.
                //   If LOW: framing error; discard frame silently.
                // --------------------------------------------------------------
                ST_STOP: begin
                    if (baud_tick) begin
                        sample_cnt <= sample_cnt + 4'd1;
                        if (sample_cnt == 4'd7) begin
                            // Center of stop bit
                            if (rx_sync2) begin
                                // Valid stop bit: output the received byte
                                rx_data <= shift_reg; // Latch complete byte
                                rx_stb  <= 1'b1;       // Pulse strobe for 1 cycle
                            end
                            // Whether valid or not: return to IDLE
                            state      <= ST_IDLE;
                            sample_cnt <= 4'd0;
                        end
                    end
                end

                default: state <= ST_IDLE; // Undefined: safe fallback
            endcase
        end
    end

endmodule
// =============================================================================
// END OF uart_rx.v
// =============================================================================
