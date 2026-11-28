// Self-checking test for image.v.
//
// Loads image.hex itself, then scans every pixel of one frame in display
// order, driving x and y the way vga.v's position counters do, and checks:
//   - the memory file holds all 5120 pixels and isn't a single colour
//   - each pixel in the picture shows the right memory word, with every
//     word drawn as a square tile, the largest that fits 80 x 64 of them
//   - the picture is centred, and everything outside it (border and
//     blanking) is black
//   - every one of the 5120 words is shown
//   - the output is one clock behind x and y (the registered RAM read),
//     including the blanking at the picture's edges
//
// RESOLUTION (0 = 640x480, 1 = 800x600, 2 = 1024x768, 3 = 1280x1024) is set
// from the Makefile.

`timescale 1ns / 1ps

module tb_image;

    parameter RESOLUTION = 0;
    `include "vga_timing.vh"
    localparam WIDTH = HFP - HBP, HEIGHT = VFP - VBP;
    localparam COLS = 80, ROWS = 64;
    // largest square tile that fits 80 x 64 of them, picture centred
    localparam TILE = (WIDTH / COLS < HEIGHT / ROWS) ? WIDTH / COLS : HEIGHT / ROWS;
    localparam LEFT = (WIDTH - COLS * TILE) / 2, TOP = (HEIGHT - ROWS * TILE) / 2;

    reg         clk = 0;
    reg  [10:0] x, y;
    reg  [10:0] px, py;     // the pixel the output should be showing
    wire [11:0] rgb;

    image #(.width(WIDTH), .height(HEIGHT)) dut(clk, x, y, rgb);

    reg [11:0] picture [0:COLS * ROWS - 1];
    reg        shown   [0:COLS * ROWS - 1];
    integer i, h, v, gx, gy, word, expected;
    integer errors = 0, colours_differ = 0, words_shown = 0;

    initial begin
        for (i = 0; i < COLS * ROWS; i = i + 1) begin
            picture[i] = 12'hxxx;
            shown[i] = 0;
        end
        $readmemh("image.hex", picture);
        for (i = 0; i < COLS * ROWS; i = i + 1) begin
            if (^picture[i] === 1'bx) begin
                if (errors < 10)
                    $display("  image.hex has no value for pixel %0d", i);
                errors = errors + 1;
            end else if (picture[i] !== picture[0])
                colours_differ = 1;
        end
        if (!colours_differ) begin
            $display("  image.hex is all one colour");
            errors = errors + 1;
        end

        x = (0 - HBP) & 11'h7ff;
        y = (0 - VBP) & 11'h7ff;
        for (v = 0; v < VLINES; v = v + 1)
            for (h = 0; h < HPIXELS; h = h + 1) begin
                // x and y are on pixel (h, v)
                px = x;
                py = y;
                #1;
                // clock edge: the RAM reads pixel (h, v), and, as in vga.v,
                // x and y and the counters in image.v move on to the next
                // pixel, so the output now shows (h, v) while x and y are
                // already past it (nonblocking, so image.v samples the old
                // values at this edge, as it would vga.v's registers)
                clk = 1;
                x <= (h + 1 == HPIXELS) ? (0 - HBP) & 11'h7ff : x + 1;
                y <= (h + 1 < HPIXELS) ? y :
                     (v + 1 == VLINES) ? (0 - VBP) & 11'h7ff : y + 1;
                #1; clk = 0; #1;

                gx = px - LEFT;     // position within the picture
                gy = py - TOP;
                if (px < WIDTH && py < HEIGHT &&
                    gx >= 0 && gx < COLS * TILE && gy >= 0 && gy < ROWS * TILE) begin
                    word = (gy / TILE) * COLS + gx / TILE;
                    expected = picture[word];
                    if (rgb === expected && !shown[word]) begin
                        shown[word] = 1;
                        words_shown = words_shown + 1;
                    end
                end else
                    expected = 0;

                if (rgb !== expected) begin
                    if (errors < 10)
                        $display("  mismatch at x=%0d y=%0d: got %03h, expected %03h",
                                 px, py, rgb, expected[11:0]);
                    errors = errors + 1;
                end
            end

        if (words_shown != COLS * ROWS) begin
            $display("  only %0d of the %0d pixels were shown", words_shown, COLS * ROWS);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS tb_image %0dx%0d: all pixels correct, %0dx%0d tiles, all %0d image pixels shown",
                     WIDTH, HEIGHT, TILE, TILE, words_shown);
        else
            $fatal(1, "FAIL tb_image %0dx%0d: %0d errors", WIDTH, HEIGHT, errors);
        $finish;
    end

endmodule
