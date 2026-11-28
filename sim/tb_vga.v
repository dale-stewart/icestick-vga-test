// Self-checking test for the top level, vga.v.
//
// Runs the full design (with a pass-through PLL stub) for several frames,
// with FRAMES_PER_PATTERN shortened to 2 so the cycle completes quickly.
// An independent pixel/line counter in the testbench checks, on every clock:
//   - hsync is low for the first 96 pixels of each 800-pixel line
//   - vsync is low for the first 2 lines of each 521-line frame
//   - the output shows the pattern expected for the current frame
//     (colors, colorbars, gradients, colors, ...), switching only at frame
//     boundaries, with colorbars' 2-bit values repeated to fill 4 bits
//   - LEDs D1-D3 show the current pattern, D4 is off and D5 (PLL lock) is on

`timescale 1ns / 1ps

module tb_vga;

    localparam HPIXELS = 800, VLINES = 521;
    localparam FRAMES_PER_PATTERN = 2;
    localparam FRAMES = 7;      // patterns 0,0,1,1,2,2,0: one full cycle plus wrap

    reg clk = 0;
    always #20 clk = ~clk;      // 25 MHz

    wire        hsync, vsync, d1, d2, d3, d4, d5;
    wire [11:0] rgb;

    vga #(.FRAMES_PER_PATTERN(FRAMES_PER_PATTERN)) dut(
        .pclk(clk), .hsync(hsync), .vsync(vsync), .rgb(rgb),
        .D1(d1), .D2(d2), .D3(d3), .D4(d4), .D5(d5));

    integer h = 0, v = 0, frame = 0, pattern;
    integer errors = 0;
    reg [11:0] expected_rgb;
    reg [5:0]  bars;

    task check(input ok, input [8*24-1:0] what);
        if (!ok) begin
            if (errors < 10)
                $display("  frame %0d hc=%0d vc=%0d: %0s wrong", frame, h, v, what);
            errors = errors + 1;
        end
    endtask

    initial begin
        while (frame < FRAMES) begin
            @(negedge clk);     // outputs are settled mid-cycle

            pattern = (frame / FRAMES_PER_PATTERN) % 3;
            bars = dut.rgb_bars6;
            case (pattern)
                0: expected_rgb = dut.rgb_colors;
                1: expected_rgb = {bars[5:4], bars[5:4], bars[3:2], bars[3:2],
                                   bars[1:0], bars[1:0]};
                2: expected_rgb = dut.rgb_gradients;
            endcase

            check(hsync === (h >= 96),   "hsync");
            check(vsync === (v >= 2),    "vsync");
            check(rgb === expected_rgb,  "rgb");
            check({d1, d2, d3} === (3'b100 >> pattern), "pattern LEDs D1-D3");
            check(d4 === 1'b0,           "LED D4");
            check(d5 === 1'b1,           "LED D5 (PLL lock)");

            // advance the testbench's own pixel/line/frame counters
            h = h + 1;
            if (h == HPIXELS) begin
                h = 0;
                v = v + 1;
                if (v == VLINES) begin
                    v = 0;
                    frame = frame + 1;
                end
            end
        end

        if (errors == 0)
            $display("PASS tb_vga: %0d frames, sync timing, pattern cycling and LEDs correct",
                     FRAMES);
        else
            $fatal(1, "FAIL tb_vga: %0d errors", errors);
        $finish;
    end

endmodule
