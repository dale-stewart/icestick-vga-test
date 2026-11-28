// Self-checking test for colorbars.v.
//
// Scans every pixel of one frame, driving x and y the way vga.v's position
// counters do, and checks each active pixel against the expected bar colour
// (eight equal bars: white, yellow, cyan, green, magenta, red, blue, black)
// and that the blanking area is black.
//
// RESOLUTION (0 = 640x480, 1 = 800x600, 2 = 1024x768, 3 = 1280x1024) is set
// from the Makefile.

`timescale 1ns / 1ps

module tb_colorbars;

    parameter RESOLUTION = 0;
    `include "vga_timing.vh"
    localparam WIDTH = HFP - HBP, HEIGHT = VFP - VBP;
    localparam BAR = WIDTH / 8;

    reg  [10:0] x, y;
    wire [5:0]  rgb;

    colorbars #(.width(WIDTH), .height(HEIGHT)) dut(x, y, rgb);

    // 6-bit colours: [5:4] red, [3:2] green, [1:0] blue
    reg [5:0] bar_colour [0:7];
    integer h, v, expected;
    integer errors = 0;

    initial begin
        bar_colour[0] = 6'b111111;  // white
        bar_colour[1] = 6'b111100;  // yellow
        bar_colour[2] = 6'b001111;  // cyan
        bar_colour[3] = 6'b001100;  // green
        bar_colour[4] = 6'b110011;  // magenta
        bar_colour[5] = 6'b110000;  // red
        bar_colour[6] = 6'b000011;  // blue
        bar_colour[7] = 6'b000000;  // black

        for (v = 0; v < VLINES; v = v + 1)
            for (h = 0; h < HPIXELS; h = h + 1) begin
                x = (h - HBP) & 11'h7ff;
                y = (v - VBP) & 11'h7ff;
                #1;
                if (x < WIDTH && y < HEIGHT)
                    expected = bar_colour[x / BAR];
                else
                    expected = 0;

                if (rgb !== expected) begin
                    if (errors < 10)
                        $display("  mismatch at x=%0d y=%0d: got %b, expected %b",
                                 x, y, rgb, expected[5:0]);
                    errors = errors + 1;
                end
            end

        if (errors == 0)
            $display("PASS tb_colorbars %0dx%0d: all pixels correct", WIDTH, HEIGHT);
        else
            $fatal(1, "FAIL tb_colorbars %0dx%0d: %0d errors", WIDTH, HEIGHT, errors);
        $finish;
    end

endmodule
