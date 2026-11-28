// Self-checking test for the top level, vga.v.
//
// Runs the full design (with a pass-through PLL stub) for several frames,
// with FRAMES_PER_PATTERN shortened to 2 so the cycle completes quickly.
// An independent pixel/line counter in the testbench checks, on every clock:
//   - hsync and vsync pulse for the right number of pixels and lines, with
//     the right polarity (high at 800x600 and 1280x1024, low otherwise)
//   - the picture sits exactly in the active area: everything outside it is
//     black, and colour-bar and image frames match the testbench's own
//     models pixel for pixel (so a wrong porch or a shifted picture is
//     caught)
//   - the output shows the pattern expected for the current frame
//     (colors, colorbars, gradients, image, colors, ...), switching only at
//     frame boundaries
//   - colour and syncs arrive together, 2 clocks after the counters (the
//     output pipeline)
//   - LEDs D1-D4 show the current pattern and D5 (PLL lock) is on
// It also checks that the PLL settings give the right pixel clock.
//
// The expected timing is written out here from the VESA modes, independently
// of vga_timing.vh, so a mistake in that file can't hide itself.
//
// RESOLUTION (0 = 640x480, 1 = 800x600, 2 = 1024x768, 3 = 1280x1024) is set
// from the Makefile.

`timescale 1ns / 1ps

module tb_vga;

    parameter RESOLUTION = 0;

    // Timing as widths: sync pulse, back porch, active, front porch.
    // SVGA, XGA and SXGA are the VESA 60 Hz modes.
    //                              1280x1024                1024x768                 800x600   640x480
    localparam H_SYNC   = (RESOLUTION == 3) ?  112 : (RESOLUTION == 2) ?  136 : (RESOLUTION == 1) ? 128 :  96;
    localparam H_BACK   = (RESOLUTION == 3) ?  248 : (RESOLUTION == 2) ?  160 : (RESOLUTION == 1) ?  88 :  48;
    localparam H_ACTIVE = (RESOLUTION == 3) ? 1280 : (RESOLUTION == 2) ? 1024 : (RESOLUTION == 1) ? 800 : 640;
    localparam H_FRONT  = (RESOLUTION == 3) ?   48 : (RESOLUTION == 2) ?   24 : (RESOLUTION == 1) ?  40 :  16;
    localparam V_SYNC   = (RESOLUTION == 3) ?    3 : (RESOLUTION == 2) ?    6 : (RESOLUTION == 1) ?   4 :   2;
    localparam V_BACK   = (RESOLUTION == 3) ?   38 : (RESOLUTION == 2) ?   29 : (RESOLUTION == 1) ?  23 :  29;
    localparam V_ACTIVE = (RESOLUTION == 3) ? 1024 : (RESOLUTION == 2) ?  768 : (RESOLUTION == 1) ? 600 : 480;
    localparam V_FRONT  = (RESOLUTION == 3) ?    1 : (RESOLUTION == 2) ?    3 : (RESOLUTION == 1) ?   1 :  10;
    localparam SYNC_HIGH = (RESOLUTION == 3) || (RESOLUTION == 1);   // sync pulse polarity
    localparam H_TOTAL  = H_SYNC + H_BACK + H_ACTIVE + H_FRONT;
    localparam V_TOTAL  = V_SYNC + V_BACK + V_ACTIVE + V_FRONT;

    localparam FRAMES_PER_PATTERN = 2;
    localparam FRAMES = 9;      // patterns 0,0,1,1,2,2,3,3,0: one full cycle plus wrap
    localparam LATENCY = 2;     // clocks from counters to output pins

    // image pattern: 80 x 64 square tiles, the largest that fit, centred
    localparam IMG_COLS = 80, IMG_ROWS = 64;
    localparam TILE = (H_ACTIVE / IMG_COLS < V_ACTIVE / IMG_ROWS) ?
                      H_ACTIVE / IMG_COLS : V_ACTIVE / IMG_ROWS;
    localparam IMG_LEFT = (H_ACTIVE - IMG_COLS * TILE) / 2;
    localparam IMG_TOP  = (V_ACTIVE - IMG_ROWS * TILE) / 2;

    reg clk = 0;
    always #4 clk = ~clk;

    wire        hsync, vsync, d1, d2, d3, d4, d5;
    wire [11:0] rgb;

    vga #(.RESOLUTION(RESOLUTION), .FRAMES_PER_PATTERN(FRAMES_PER_PATTERN)) dut(
        .pclk(clk), .hsync(hsync), .vsync(vsync), .rgb(rgb),
        .D1(d1), .D2(d2), .D3(d3), .D4(d4), .D5(d5));

    integer h = 0, v = 0, frame = 0, pattern, samples = 0, i;
    integer errors = 0;
    reg [11:0] bar_colour [0:7];
    reg [11:0] picture [0:IMG_COLS * IMG_ROWS - 1];
    integer    ix, iy;      // position in the image pattern's picture
    integer    ax, ay;      // position in the active area, per this testbench
    reg        in_active;
    real       pixel_mhz, expected_mhz;

    // Expected outputs for the last LATENCY+1 pixels; [0] is the current one.
    reg [11:0] exp_rgb   [0:LATENCY];
    reg        exp_hsync [0:LATENCY];
    reg        exp_vsync [0:LATENCY];

    task check(input ok, input [8*24-1:0] what);
        if (!ok) begin
            if (errors < 10)
                $display("  frame %0d hc=%0d vc=%0d: %0s wrong", frame, h, v, what);
            errors = errors + 1;
        end
    endtask

    initial begin
        // PLL: 12 MHz * (DIVF+1) / ((DIVR+1) * 2^DIVQ)
        pixel_mhz = 12.0 * (dut.uut.DIVF + 1) / ((dut.uut.DIVR + 1) * (1 << dut.uut.DIVQ));
        // nearest the PLL can make to 108, 65, 40 and 25.175 MHz
        expected_mhz = (RESOLUTION == 3) ? 108.0 : (RESOLUTION == 2) ? 65.25 :
                       (RESOLUTION == 1) ? 39.75 : 25.125;
        bar_colour[0] = 12'hfff;    // white
        bar_colour[1] = 12'hff0;    // yellow
        bar_colour[2] = 12'h0ff;    // cyan
        bar_colour[3] = 12'h0f0;    // green
        bar_colour[4] = 12'hf0f;    // magenta
        bar_colour[5] = 12'hf00;    // red
        bar_colour[6] = 12'h00f;    // blue
        bar_colour[7] = 12'h000;    // black
        $readmemh("image.hex", picture);

        if (pixel_mhz != expected_mhz) begin
            $display("  PLL gives %f MHz, expected %f MHz", pixel_mhz, expected_mhz);
            errors = errors + 1;
        end

        while (frame < FRAMES) begin
            @(negedge clk);     // outputs are settled mid-cycle

            // Line up with the design's counters on the first sample (the
            // first negedge comes after the first clock edge, so they have
            // already moved on from 0). After this the testbench counts
            // independently.
            if (samples == 0) begin
                h = dut.hc;
                v = dut.vc;
            end

            // what the pins should show for the pixel the counters are on now
            for (i = LATENCY; i > 0; i = i - 1) begin
                exp_rgb[i]   = exp_rgb[i - 1];
                exp_hsync[i] = exp_hsync[i - 1];
                exp_vsync[i] = exp_vsync[i - 1];
            end
            pattern = (frame / FRAMES_PER_PATTERN) % 4;
            ax = h - (H_SYNC + H_BACK);
            ay = v - (V_SYNC + V_BACK);
            in_active = (ax >= 0 && ax < H_ACTIVE && ay >= 0 && ay < V_ACTIVE);
            if (!in_active)
                exp_rgb[0] = 12'h000;
            else case (pattern)
                // colors and gradients are checked pixel by pixel in their
                // own tests; here they just have to be the selected pattern
                0: exp_rgb[0] = dut.rgb_colors;
                // colour bars: this testbench's own model, independent of the
                // design's x/y counters
                1: exp_rgb[0] = bar_colour[ax / (H_ACTIVE / 8)];
                2: exp_rgb[0] = dut.rgb_gradients;
                // image: this testbench's own model, from image.hex
                3: begin
                    ix = ax - IMG_LEFT;
                    iy = ay - IMG_TOP;
                    if (ix >= 0 && ix < IMG_COLS * TILE && iy >= 0 && iy < IMG_ROWS * TILE)
                        exp_rgb[0] = picture[(iy / TILE) * IMG_COLS + ix / TILE];
                    else
                        exp_rgb[0] = 12'h000;
                end
            endcase
            exp_hsync[0] = (h < H_SYNC) ? SYNC_HIGH : !SYNC_HIGH;
            exp_vsync[0] = (v < V_SYNC) ? SYNC_HIGH : !SYNC_HIGH;

            // the pins show the pixel from LATENCY clocks ago
            if (samples >= LATENCY) begin
                check(rgb   === exp_rgb[LATENCY],   "rgb");
                check(hsync === exp_hsync[LATENCY], "hsync");
                check(vsync === exp_vsync[LATENCY], "vsync");
            end
            check({d1, d2, d3, d4} === (4'b1000 >> pattern), "pattern LEDs D1-D4");
            check(d5 === 1'b1, "LED D5 (PLL lock)");
            samples = samples + 1;

            // advance the testbench's own pixel/line/frame counters
            h = h + 1;
            if (h == H_TOTAL) begin
                h = 0;
                v = v + 1;
                if (v == V_TOTAL) begin
                    v = 0;
                    frame = frame + 1;
                end
            end
        end

        if (errors == 0)
            $display("PASS tb_vga %0dx%0d: %0d frames, PLL, sync timing, pattern cycling and LEDs correct",
                     H_ACTIVE, V_ACTIVE, FRAMES);
        else
            $fatal(1, "FAIL tb_vga %0dx%0d: %0d errors", H_ACTIVE, V_ACTIVE, errors);
        $finish;
    end

endmodule
