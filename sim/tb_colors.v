// Self-checking test for colors.v.
//
// Drives every (hc, vc) position in one frame and checks:
//   - each active pixel has the colour the tile layout says it should
//   - every pixel outside the active area is black
//   - all 4096 colours appear

`timescale 1ns / 1ps

module tb_colors;

    localparam HBP = 144, HFP = 784, VBP = 31, VFP = 511;
    localparam HPIXELS = 800, VLINES = 521;

    reg  [9:0]  hc, vc;
    wire [11:0] rgb;

    colors #(.hbp(HBP), .hfp(HFP), .vbp(VBP), .vfp(VFP)) dut(vc, hc, rgb);

    reg     seen [0:4095];
    integer i, h, v, x, y, col, row, expected;
    integer errors = 0, distinct = 0;

    initial begin
        for (i = 0; i < 4096; i = i + 1)
            seen[i] = 0;

        for (v = 0; v < VLINES; v = v + 1)
            for (h = 0; h < HPIXELS; h = h + 1) begin
                hc = h; vc = v; #1;
                if (h >= HBP && h < HFP && v >= VBP && v < VFP) begin
                    x = h - HBP;  y = v - VBP;
                    col = x / 5;  row = y / 15;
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
                        $display("  mismatch at hc=%0d vc=%0d: got %03h, expected %03h",
                                 h, v, rgb, expected[11:0]);
                    errors = errors + 1;
                end
            end

        if (distinct != 4096) begin
            $display("  only %0d distinct colours, expected 4096", distinct);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS tb_colors: all pixels correct, %0d distinct colours", distinct);
        else
            $fatal(1, "FAIL tb_colors: %0d errors", errors);
        $finish;
    end

endmodule
