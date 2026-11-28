// Self-checking test for colors.v.
//
// Scans every pixel of one frame in display order, driving x and y the way
// vga.v's position counters do, and checks:
//   - each active pixel has the colour the tile layout says it should
//   - every pixel outside the active area is black
//   - all 4096 colours appear
//
// RESOLUTION (0 = 640x480, 1 = 1280x1024) is set from the Makefile.

`timescale 1ns / 1ps

module tb_colors;

    parameter RESOLUTION = 0;
    `include "vga_timing.vh"
    localparam WIDTH = HFP - HBP, HEIGHT = VFP - VBP;
    localparam CELL_W = WIDTH / 128, CELL_H = HEIGHT / 32;

    reg         clk = 0;
    reg  [10:0] x, y;
    wire [11:0] rgb;

    colors #(.width(WIDTH), .height(HEIGHT)) dut(clk, x, y, rgb);

    reg     seen [0:4095];
    integer i, h, v, col, row, expected;
    integer errors = 0, distinct = 0;

    initial begin
        for (i = 0; i < 4096; i = i + 1)
            seen[i] = 0;

        for (v = 0; v < VLINES; v = v + 1)
            for (h = 0; h < HPIXELS; h = h + 1) begin
                x = (h - HBP) & 11'h7ff;
                y = (v - VBP) & 11'h7ff;
                #1;
                if (x < WIDTH && y < HEIGHT) begin
                    col = x / CELL_W;
                    row = y / CELL_H;
                    // red = tile (row bit 4, col bits 6:4), green = row bits 3:0,
                    // blue = col bits 3:0
                    expected = (((row >> 4) & 1) << 11) | (((col >> 4) & 7) << 8)
                             | ((row & 15) << 4) | (col & 15);
                    if (!seen[rgb]) begin
                        seen[rgb] = 1;
                        distinct = distinct + 1;
                    end
                end else
                    expected = 0;

                if (rgb !== expected) begin
                    if (errors < 10)
                        $display("  mismatch at x=%0d y=%0d: got %03h, expected %03h",
                                 x, y, rgb, expected[11:0]);
                    errors = errors + 1;
                end

                // clock edge: the counters in colors.v step with x and y
                clk = 1; #1; clk = 0;
            end

        if (distinct != 4096) begin
            $display("  only %0d distinct colours, expected 4096", distinct);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS tb_colors %0dx%0d: all pixels correct, %0d distinct colours",
                     WIDTH, HEIGHT, distinct);
        else
            $fatal(1, "FAIL tb_colors %0dx%0d: %0d errors", WIDTH, HEIGHT, errors);
        $finish;
    end

endmodule
