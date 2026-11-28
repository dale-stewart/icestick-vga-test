// Self-checking test for gradients.v.
//
// Scans every pixel of one frame, driving x and y the way vga.v's position
// counters do, and checks each active pixel against the expected ramp (four
// equal bands: red, green, blue, grey; 16 steps, each the largest power of
// two no more than width/20 pixels, centred with black margins) and that the
// blanking area is black.
// Also checks that every band reaches all 16 levels.
//
// RESOLUTION (0 = 640x480, 1 = 800x600, 2 = 1024x768, 3 = 1280x1024) is set
// from the Makefile.

`timescale 1ns / 1ps

module tb_gradients;

    parameter RESOLUTION = 0;
    `include "vga_timing.vh"
    localparam WIDTH = HFP - HBP, HEIGHT = VFP - VBP;
    localparam BAND = HEIGHT / 4;
    integer STEP, MARGIN;

    reg  [10:0] x, y;
    wire [11:0] rgb;

    gradients #(.width(WIDTH), .height(HEIGHT)) dut(x, y, rgb);

    reg     seen [0:63];        // [band * 16 + level]
    integer i, h, v, band, level, expected;
    integer errors = 0;

    initial begin
        for (i = 0; i < 64; i = i + 1)
            seen[i] = 0;

        // largest power of two no more than WIDTH / 20
        STEP = 1;
        while (STEP * 2 <= WIDTH / 20)
            STEP = STEP * 2;
        MARGIN = (WIDTH - 16 * STEP) / 2;

        for (v = 0; v < VLINES; v = v + 1)
            for (h = 0; h < HPIXELS; h = h + 1) begin
                x = (h - HBP) & 11'h7ff;
                y = (v - VBP) & 11'h7ff;
                #1;
                expected = 0;
                if (x >= MARGIN && x < WIDTH - MARGIN && y < HEIGHT) begin
                    level = (x - MARGIN) / STEP;
                    band  = y / BAND;
                    case (band)
                        0: expected = level << 8;                              // red
                        1: expected = level << 4;                              // green
                        2: expected = level;                                   // blue
                        3: expected = (level << 8) | (level << 4) | level;     // grey
                    endcase
                    if (rgb === expected)
                        seen[band * 16 + level] = 1;
                end

                if (rgb !== expected) begin
                    if (errors < 10)
                        $display("  mismatch at x=%0d y=%0d: got %03h, expected %03h",
                                 x, y, rgb, expected[11:0]);
                    errors = errors + 1;
                end
            end

        for (i = 0; i < 64; i = i + 1)
            if (!seen[i]) begin
                $display("  band %0d never showed level %0d", i / 16, i % 16);
                errors = errors + 1;
            end

        if (errors == 0)
            $display("PASS tb_gradients %0dx%0d: all pixels correct, all 16 levels in all 4 bands",
                     WIDTH, HEIGHT);
        else
            $fatal(1, "FAIL tb_gradients %0dx%0d: %0d errors", WIDTH, HEIGHT, errors);
        $finish;
    end

endmodule
