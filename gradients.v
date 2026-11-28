// 16-step gradient test pattern for 4-bit-per-channel output.
//
// The active 640x480 area is split into four horizontal bands of 120 lines:
// red, green, blue and grey. Each band is a 16-step ramp from level 0 to 15,
// 32 pixels per step (512 pixels), centred with a 64-pixel black margin on
// each side. Every step should look distinct; uneven or repeated steps point
// to a missing or swapped colour bit.

module gradients
   #(
    parameter hbp = 144,
    parameter hfp = 784,
    parameter vbp = 31,
    parameter vfp = 511
    )
    (
    input [9:0] vc,
    input [9:0] hc,
    output reg [11:0] rgb      // [11:8] red, [7:4] green, [3:0] blue
    );

    wire [9:0] x = hc - hbp;          // 0..639 inside the active area
    wire [9:0] y = vc - vbp;          // 0..479 inside the active area
    wire [9:0] ramp_x = x - 10'd64;   // 0..511 inside the ramp
    wire [3:0] level = ramp_x[8:5];   // 32 pixels per step

    wire active = (hc >= hbp) && (hc < hfp) && (vc >= vbp) && (vc < vfp);
    wire in_ramp = (x >= 10'd64) && (x < 10'd576);

    always @*
    begin
        rgb = 12'h000;
        if (active && in_ramp)
        begin
            if (y < 10'd120)
                rgb = {level, 4'h0, 4'h0};      // red
            else if (y < 10'd240)
                rgb = {4'h0, level, 4'h0};      // green
            else if (y < 10'd360)
                rgb = {4'h0, 4'h0, level};      // blue
            else
                rgb = {level, level, level};    // grey
        end
    end

endmodule
