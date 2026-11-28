// All 4096 colours (4 bits per channel) on one screen.
//
// The active 640x480 area is a grid of 128 x 32 cells, each 5 pixels wide
// and 15 lines tall, so every pixel belongs to exactly one cell. The cells
// are grouped into 16 tiles of 16 x 16 cells (80 x 240 pixels), 8 tiles
// across and 2 down:
//
//   - each tile has one red level: 0-7 along the top row, 8-15 along the
//     bottom row, left to right
//   - within a tile, blue increases left to right (0-15)
//   - within a tile, green increases top to bottom (0-15)

module colors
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

    wire [9:0] x = hc - hbp;   // 0..639 inside the active area
    wire [9:0] y = vc - vbp;   // 0..479 inside the active area

    // Divide by constants with multiply-and-shift, which needs only adders.
    // Both are exact over the active range (x 0..639, y 0..479).
    wire [17:0] x_scaled = x * 8'd205;    // x / 5  = (x * 205) >> 10
    wire [19:0] y_scaled = y * 10'd547;   // y / 15 = (y * 547) >> 13
    wire [6:0] col = x_scaled[16:10];     // 0..127
    wire [4:0] row = y_scaled[17:13];     // 0..31

    wire [3:0] red   = {row[4], col[6:4]};
    wire [3:0] green = row[3:0];
    wire [3:0] blue  = col[3:0];

    wire active = (hc >= hbp) && (hc < hfp) && (vc >= vbp) && (vc < vfp);

    always @*
    begin
        if (active)
            rgb = {red, green, blue};
        else
            rgb = 12'h000;
    end

endmodule
