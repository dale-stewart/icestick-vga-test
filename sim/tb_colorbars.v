// Self-checking test for colorbars.v.
//
// Drives every (hc, vc) position in one frame and checks each active pixel
// against the expected bar colour (eight 80-pixel bars: white, yellow, cyan,
// green, magenta, red, blue, black) and that the blanking area is black.

`timescale 1ns / 1ps

module tb_colorbars;

    localparam HBP = 144, HFP = 784, VBP = 31, VFP = 511;
    localparam HPIXELS = 800, VLINES = 521;

    reg  [9:0] hc, vc;
    wire [5:0] rgb;

    colorbars #(.hbp(HBP), .hfp(HFP), .vbp(VBP), .vfp(VFP)) dut(vc, hc, rgb);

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
                hc = h; vc = v; #1;
                if (h >= HBP && h < HFP && v >= VBP && v < VFP)
                    expected = bar_colour[(h - HBP) / 80];
                else
                    expected = 0;

                if (rgb !== expected) begin
                    if (errors < 10)
                        $display("  mismatch at hc=%0d vc=%0d: got %b, expected %b",
                                 h, v, rgb, expected[5:0]);
                    errors = errors + 1;
                end
            end

        if (errors == 0)
            $display("PASS tb_colorbars: all pixels correct");
        else
            $fatal(1, "FAIL tb_colorbars: %0d errors", errors);
        $finish;
    end

endmodule
