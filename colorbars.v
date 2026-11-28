// Colour bar test pattern, 4 bits per channel.
//
// Eight equal-width vertical bars across the active area: white, yellow,
// cyan, green, magenta, red, blue, black (80, 100, 128 or 160 pixels each at
// 640x480, 800x600, 1024x768 or 1280x1024). Black outside the active area.
//
// x and y are the position within the active area (see vga.v); outside it
// they are >= width or >= height.

module colorbars
   #(
    parameter width  = 640,     // active pixels per line
    parameter height = 480      // active lines per frame
    )
    (
    input [10:0] x,
    input [10:0] y,
    output reg [11:0] rgb       // [11:8] red, [7:4] green, [3:0] blue
    );

    localparam BAR = width / 8;     // bar width in pixels

    wire active = (x < width) && (y < height);

    always @*
    begin
        if (!active)
            rgb = 12'h000;
        else if (x < 1 * BAR)
            rgb = 12'hfff;    // white
        else if (x < 2 * BAR)
            rgb = 12'hff0;    // yellow
        else if (x < 3 * BAR)
            rgb = 12'h0ff;    // cyan
        else if (x < 4 * BAR)
            rgb = 12'h0f0;    // green
        else if (x < 5 * BAR)
            rgb = 12'hf0f;    // magenta
        else if (x < 6 * BAR)
            rgb = 12'hf00;    // red
        else if (x < 7 * BAR)
            rgb = 12'h00f;    // blue
        else
            rgb = 12'h000;    // black
    end

endmodule
