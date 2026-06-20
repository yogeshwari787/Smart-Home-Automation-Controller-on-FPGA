# 📋 Interview Cheat Sheet — Smart Home Automation FPGA

## Q1: Why use clock-enable instead of a divided clock?
**A:** Clock dividers create multiple clock domains → CDC problems (metastability, timing). Clock-enable keeps everything on ONE clock; a counter generates a single-cycle HIGH pulse at the target rate. All flip-flops share the same clock edge — only the enable gates when they update.

---

## Q2: What is a 2-FF synchronizer and why is it needed?
**A:** Two flip-flops in series on the async input path. The first FF captures the input (may be metastable). By the second FF's setup time, the metastable state has resolved. This reduces MTBF from milliseconds to millions of years. Required for ALL inputs crossing from an asynchronous domain (buttons, sensors) into the synchronous FPGA clock domain.

---

## Q3: Explain 8-bit PWM generation.
**A:** 8-bit counter counts 0→255 at tick_1k (1 kHz) rate, then wraps. Output = HIGH when counter < duty. Duty=128 → 50% on time. Duty=0 → always OFF. Duty=255 → 255/256 ≈ 100% ON. PWM period = 256 × 1ms = 256ms. Higher tick rate → higher PWM frequency.

---

## Q4: What is the FSM priority order and why?
**A:** ALARM > MANUAL > AUTO > SCHED. Justification:
- ALARM: hardware safety (overcurrent) must override everything — physical danger
- MANUAL: user physically present → their intent overrides automation  
- AUTO: sensor input is real-time → beats pre-programmed schedule
- SCHED: lowest priority; schedule is a fallback when no direct input

---

## Q5: How does 16x oversampling improve UART reliability?
**A:** Samples the RX line 16× per bit period. Bit is read at sample 7 (center of bit). Even if the transmitter clock is off by ±6.25% (1/16), the sample still hits the valid data window. Also allows glitch detection: if start bit samples HIGH at center, it was a noise spike → ignore and return to IDLE.

---

## Q6: How does XOR checksum work and what does it detect?
**A:** CHK = CMD ⊕ LEN ⊕ payload[0] ⊕ … ⊕ payload[N]. Receiver computes same XOR; compares with received CHK byte. If mismatch → frame silently discarded. Detects: any single byte error, most multi-byte errors. Does NOT detect: swapped bytes with equal XOR. Sufficient for noisy serial links; CRC-16 is stronger alternative.

---

## Q7: Explain night mode implementation.
**A:** A parameter `NIGHT_CAP = 40`. In the output assignment block (combinational): `dutyL0 = (rL0 > NIGHT_CAP && night_mode) ? NIGHT_CAP : rL0`. Applies to all 6 output channels. ALARM state bypasses this cap — full brightness needed for visibility/evacuation. Night mode does not affect relay outputs.

---

## Q8: How does the scene ROM synthesize in FPGA?
**A:** The `case` block in scenes.v is registered (clocked). Vivado infers this as:
- **LUT RAM** (if small, <64 bytes) — uses LUT6s in SRL/RAM mode
- **Block BRAM** (if large, >512 bytes) — uses 36Kb/18Kb BRAM primitives
Our 8 scenes × ~7 bytes = 56 bytes → fits in distributed LUT RAM. BRAM = 0 in synthesis report.

---

## Q9: How is the ALARM relay cutoff guaranteed in hardware?
**A:** The sequential output block executes `rR <= 4'b0000` in the S_ALARM case on every clock edge. The combinational output assigns `relays = rR`. Since it's registered (not just combinational), there's no glitch path: relays can only change state on a clock edge, and in ALARM state they are always driven to 0 on every clock.

---

## Q10: How would you add 4 more light channels (L4–L7)?
**A:**
1. Add `output wire L4_PWM..L7_PWM` to `top.v` port list
2. Add `wire [7:0] dL4..dL7` internal wires in `top.v`  
3. Add 4 more `pwm8` instances connected to dL4–dL7
4. Add `output reg [7:0] dutyL4..dutyL7` to `ctrl_fsm.v`
5. Add `reg [7:0] rL4..rL7` internal regs; set them in each FSM case
6. Expand `scenes.v` to output L4–L7 fields (widen scene ROM)
7. Update XDC with 4 new output pins
No core FSM changes needed — just extend existing pattern.

---

### 📊 Key Numbers to Memorize

| Parameter | Value |
|-----------|-------|
| Clock | 50 MHz |
| PWM tick | 1 kHz |
| Debounce tick | 10 Hz |
| PWM resolution | 8-bit (256 levels) |
| PWM frequency | ~3.9 Hz (256 × 1ms) |
| Baud rate | 115,200 bps |
| UART oversampling | 16× |
| Debounce CNT buttons | 3 ticks = 300 ms |
| Debounce CNT sensors | 1 tick = 100 ms |
| AUTO idle timeout | 30 ticks = 3 s |
| Night mode cap | duty = 40 |
| Scene count | 8 (3-bit index) |
| FSM states | 4 (2-bit encoding) |
| Estimated LUTs | ~150–300 |
| Estimated FFs | ~100–200 |
