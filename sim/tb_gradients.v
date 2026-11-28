// Self-checking test for gradients.v.
//
// Drives every (hc, vc) position in one frame and checks each active pixel
// against the expected ramp (four 120-line bands: red, green, blue, grey;
// 16 steps of 32 pixels with a 64-pixel black margin each side) and that the
// blanking area is black. Also checks that every band reaches all 16 levels.

`timescale 1ns / 1ps

module tb_gradients;

    localparam HBP = 144, HFP = 784, VBP = 31, VFP = 511;
    localparam HPIXELS = 800, VLINES = 521;

    reg  [9:0]  hc, vc;
    wire [11:0] rgb;

    gradients #(.hbp(HBP), .hfp(HFP), .vbp(VBP), .vfp(VFP)) dut(vc, hc, rgb);

    reg     seen [0:63];        // [band * 16 + level]
    integer i, h, v, x, y, band, level, expected;
    integer errors = 0;

    initial begin
        for (i = 0; i < 64; i = i + 1)
            seen[i] = 0;

        for (v = 0; v < VLINES; v = v + 1)
            for (h = 0; h < HPIXELS; h = h + 1) begin
                hc = h; vc = v; #1;
                expected = 0;
                if (h >= HBP && h < HFP && v >= VBP && v < VFP) begin
                    x = h - HBP;  y = v - VBP;
                    if (x >= 64 && x < 576) begin
                        level = (x - 64) / 32;
                        band  = y / 120;
                        case (band)
                            0: expected = level << 8;                              // red
                            1: expected = level << 4;                              // green
                            2: expected = level;                                   // blue
                            3: expected = (level << 8) | (level << 4) | level;     // grey
                        endcase
                        if (rgb === expected)
                            seen[band * 16 + level] = 1;
                    end
                end

                if (rgb !== expected) begin
                    if (errors < 10)
                        $display("  mismatch at hc=%0d vc=%0d: got %03h, expected %03h",
                                 h, v, rgb, expected[11:0]);
                    errors = errors + 1;
                end
            end

        for (i = 0; i < 64; i = i + 1)
            if (!seen[i]) begin
                $display("  band %0d never showed level %0d", i / 16, i % 16);
                errors = errors + 1;
            end

        if (errors == 0)
            $display("PASS tb_gradients: all pixels correct, all 16 levels in all 4 bands");
        else
            $fatal(1, "FAIL tb_gradients: %0d errors", errors);
        $finish;
    end

endmodule
