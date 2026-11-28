// Colour bar test pattern, 2 bits per channel.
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
    output reg [5:0] rgb        // [5:4] red, [3:2] green, [1:0] blue
    );

    localparam BAR = width / 8;     // bar width in pixels

    wire active = (x < width) && (y < height);

    always @*
    begin
        if (!active)
            rgb = 6'b000000;
        else if (x < 1 * BAR)
            rgb = 6'b111111;    // white
        else if (x < 2 * BAR)
            rgb = 6'b111100;    // yellow
        else if (x < 3 * BAR)
            rgb = 6'b001111;    // cyan
        else if (x < 4 * BAR)
            rgb = 6'b001100;    // green
        else if (x < 5 * BAR)
            rgb = 6'b110011;    // magenta
        else if (x < 6 * BAR)
            rgb = 6'b110000;    // red
        else if (x < 7 * BAR)
            rgb = 6'b000011;    // blue
        else
            rgb = 6'b000000;    // black
    end

endmodule
