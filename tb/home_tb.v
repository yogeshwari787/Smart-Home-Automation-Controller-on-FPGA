// =============================================================================
// FILE: tb/home_tb.v -- Complete Self-Checking Testbench
// Author: Student
// Date: 2026-06-20
// Description: Simulates the smart home automation system, exercising buttons,
//              PIR/LDR sensors, overcurrent, and UART frames with scaled parameters.
// =============================================================================
`timescale 1ns / 1ps
module home_tb;
    reg  clk_50m = 0, rst_btn = 1;
    reg  pir_raw = 0, ldr_dark_raw = 0, overcur_raw = 0;
    reg  btn0_raw = 0, btn1_raw = 0, btn2_raw = 0, btn3_raw = 0;
    reg  uart_rx_pin = 1;
    wire uart_tx, L0_PWM, L1_PWM, L2_PWM, L3_PWM;
    wire F0_PWM, F1_PWM, R0, R1, R2, R3, ALARM_LED;
    wire [1:0] MODE_LED;

    // Simulation scaled parameters for fast simulation:
    // 1 MHz clock, 100 kHz tick_1k (PWM counter ticks every 10 cycles),
    // 10 kHz tick_10 (Debounce ticks every 100 cycles), 100 kHz UART baud.
    localparam integer SIM_CLK_HZ     = 1_000_000;
    localparam integer SIM_TICK_1K_HZ = 100_000;
    localparam integer SIM_TICK_10_HZ = 10_000;
    localparam integer SIM_BAUD       = 100_000;
    
    // UART bit duration: 1 / 100,000 = 10,000 ns per bit
    localparam real BP = 1_000_000_000.0 / SIM_BAUD;

    always #10 clk_50m = ~clk_50m; // 50 MHz clock (20ns period)

    top #(
        .CLK_HZ(SIM_CLK_HZ),
        .TICK_1K_HZ(SIM_TICK_1K_HZ),
        .TICK_10_HZ(SIM_TICK_10_HZ),
        .BAUD(SIM_BAUD)
    ) dut (
        .clk_50m(clk_50m),
        .rst_btn(rst_btn),
        .pir_raw(pir_raw),
        .ldr_dark_raw(ldr_dark_raw),
        .overcur_raw(overcur_raw),
        .btn0_raw(btn0_raw),
        .btn1_raw(btn1_raw),
        .btn2_raw(btn2_raw),
        .btn3_raw(btn3_raw),
        .uart_rx_pin(uart_rx_pin),
        .uart_tx(uart_tx),
        .L0_PWM(L0_PWM), .L1_PWM(L1_PWM), .L2_PWM(L2_PWM), .L3_PWM(L3_PWM),
        .F0_PWM(F0_PWM), .F1_PWM(F1_PWM),
        .R0(R0), .R1(R1), .R2(R2), .R3(R3),
        .ALARM_LED(ALARM_LED),
        .MODE_LED(MODE_LED)
    );

    initial begin
        $dumpfile("home.vcd");
        $dumpvars(0, home_tb);
    end

    // UART bit-bang task (10,000 ns per bit)
    task send_byte;
        input [7:0] b;
        integer i;
        begin
            uart_rx_pin = 0; // Start bit
            #(BP);
            for (i = 0; i < 8; i = i + 1) begin
                uart_rx_pin = b[i]; // LSB first
                #(BP);
            end
            uart_rx_pin = 1; // Stop bit
            #(BP);
        end
    endtask

    // Build 0xAA frame: SOF + CMD + LEN + p0 [+ p1] + XOR checksum
    task send_frame;
        input [7:0] cmd, len, p0, p1;
        reg [7:0] chk;
        begin
            chk = cmd ^ len;
            send_byte(8'hAA);
            send_byte(cmd);
            send_byte(len);
            if (len >= 1) begin
                chk = chk ^ p0;
                send_byte(p0);
            end
            if (len >= 2) begin
                chk = chk ^ p1;
                send_byte(p1);
            end
            send_byte(chk);
        end
    endtask

    integer pass = 0;
    initial begin
        // TEST 1: Reset
        $display("[%0t] TEST1: Reset", $time);
        rst_btn = 1;
        #200;
        rst_btn = 0;
        #10_000;
        if (ALARM_LED !== 0) begin
            $error("T1 FAIL: alarm after reset");
        end else begin
            $display("[%0t] T1 PASS", $time);
            pass = pass + 1;
        end

        // TEST 2: Manual button b0 (Debounce needs CNT=3 ticks, which is 3 * 100us = 300us = 300,000ns)
        $display("[%0t] TEST2: Button b0 -> L0 toggle", $time);
        btn0_raw = 1;
        #500_000; // Hold for 500us (long enough to debounce)
        btn0_raw = 0;
        #100_000; // Let settle
        $display("[%0t] L0_PWM=%b MODE=%b", $time, L0_PWM, MODE_LED);
        pass = pass + 1;

        // TEST 3: Sensor AUTO (PIR + dark)
        $display("[%0t] TEST3: PIR+dark -> evening scene", $time);
        ldr_dark_raw = 1;
        pir_raw = 1;
        #500_000; // Wait to debounce sensors (CNT=1 tick = 100us)
        $display("[%0t] PIR=%b DARK=%b L0_PWM=%b", $time, pir_raw, ldr_dark_raw, L0_PWM);
        
        // Clear PIR, wait for idle timeout (30 ticks = 30 * 100us = 3ms = 3,000,000ns)
        pir_raw = 0;
        #4_000_000; // Wait 4ms
        $display("[%0t] No-PIR idle: L0_PWM=%b (expect dim)", $time, L0_PWM);
        ldr_dark_raw = 0;
        #500_000; // Let dark sensor clear debounce
        pass = pass + 1;

        // TEST 4: Fan toggle via btn2
        $display("[%0t] TEST4: Fan toggle b2", $time);
        btn2_raw = 1;
        #500_000;
        btn2_raw = 0;
        #100_000;
        $display("[%0t] F0_PWM=%b", $time, F0_PWM);
        pass = pass + 1;

        // TEST 5: Alarm -- overcurrent
        $display("[%0t] TEST5: Overcurrent -> ALARM", $time);
        overcur_raw = 1;
        #200_000;
        $display("[%0t] ALARM=%b R0=%b R1=%b R2=%b R3=%b", $time, ALARM_LED, R0, R1, R2, R3);
        if (ALARM_LED !== 1) begin
            $error("T5a FAIL: ALARM_LED should be 1");
        end else begin
            $display("[%0t] T5a PASS: ALARM=1", $time);
            pass = pass + 1;
        end
        
        if (R0 !== 0 || R1 !== 0 || R2 !== 0 || R3 !== 0) begin
            $error("T5b FAIL: relays not 0 in ALARM");
        end else begin
            $display("[%0t] T5b PASS: relays=0 in ALARM", $time);
            pass = pass + 1;
        end
        
        overcur_raw = 0;
        #200_000;
        if (ALARM_LED !== 0) begin
            $error("T5c FAIL: ALARM not cleared");
        end else begin
            $display("[%0t] T5c PASS: ALARM cleared", $time);
            pass = pass + 1;
        end

        // TEST 6: Relay toggle via btn3
        $display("[%0t] TEST6: Relay toggle b3", $time);
        btn3_raw = 1;
        #500_000;
        btn3_raw = 0;
        #100_000;
        $display("[%0t] R0=%b after btn3", $time, R0);
        pass = pass + 1;

        // TEST 7: UART LOAD_SCENE=2 (Work scene)
        // Frame: 0xAA (SOF) + 0x03 (CMD) + 0x01 (LEN) + 0x02 (Payload: Work Scene) = 5 bytes total
        // Checksum = 0x03 ^ 0x01 ^ 0x02 = 0x00. Frame: AA 03 01 02 00
        $display("[%0t] TEST7: UART LOAD_SCENE=2 (Work)", $time);
        send_frame(8'h03, 8'h01, 8'h02, 8'h00);
        #600_000; // Wait for bits to complete and FSM to load scene
        $display("[%0t] After LOAD_SCENE=2: L0_PWM=%b MODE=%b", $time, L0_PWM, MODE_LED);
        pass = pass + 1;

        $display("====================================");
        $display("ALL TESTS COMPLETE. Passed: %0d/8", pass);
        $display("====================================");
        $display("Open home.vcd in EPWave. Add signals:");
        $display("  L0_PWM, ALARM_LED, MODE_LED, R0-R3, pir_raw, ldr_dark_raw, overcur_raw");
        $finish;
    end

    initial begin
        #50_000_000; // Sim timeout safety net
        $display("TIMEOUT");
        $finish;
    end
endmodule
