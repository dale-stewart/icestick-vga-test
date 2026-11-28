// All 4096 colours (4 bits per channel) on one screen.
//
// The colours are laid out as a grid of 128 x 32 cells, using the largest
// whole-pixel cell size that fits, centred with a black border if the
// screen isn't an exact multiple:
//
//   640 x 480:   cells 5 x 15,  no border
//   800 x 600:   cells 6 x 18,  16-pixel border left and right, 12 lines top and bottom
//   1024 x 768:  cells 8 x 24,  no border
//   1280 x 1024: cells 10 x 32, no border
//
// The cells are grouped into 16 tiles of 16 x 16 cells, 8 tiles across and
// 2 down:
//
//   - each tile has one red level: 0-7 along the top row, 8-15 along the
//     bottom row, left to right
//   - within a tile, blue increases left to right (0-15)
//   - within a tile, green increases top to bottom (0-15)
//
// x and y are the position within the active area from vga.v's position
// counters: x steps by one each clock and wraps modulo 2048, so it is 2047
// (-1) on the pixel before the active area and >= width after it; y does
// the same per line. The cell column and row come from small counters that
// step in lock-step with x and y, rather than from dividing x and y, which
// is too slow at the 108 MHz SXGA pixel clock.

module colors
   #(
    parameter width  = 640,     // active pixels per line
    parameter height = 480      // active lines per frame
    )
    (
    input clk,
    input [10:0] x,
    input [10:0] y,
    output reg [11:0] rgb       // [11:8] red, [7:4] green, [3:0] blue
    );

    localparam CELL_W = width / 128;            // pixels per cell
    localparam CELL_H = height / 32;            // lines per cell
    localparam GRID_W = 128 * CELL_W;
    localparam GRID_H = 32 * CELL_H;
    localparam LEFT   = (width - GRID_W) / 2;   // border width
    localparam TOP    = (height - GRID_H) / 2;  // border height

    // x and y one before the grid starts (2047 = -1 when there's no border)
    localparam [10:0] X_BEFORE = (LEFT + 2047) % 2048;
    localparam [10:0] Y_BEFORE = (TOP + 2047) % 2048;

    // Column counter: restarts on the clock edge where x reaches the grid's
    // left edge, so col and cx always describe the pixel x is on.
    reg [6:0] col = 0;      // 0..127
    reg [4:0] cx  = 0;      // pixel within the cell, 0..CELL_W-1

    always @(posedge clk)
    begin
        if (x == X_BEFORE)
        begin
            col <= 0;
            cx  <= 0;
        end
        else if (cx == CELL_W - 1)
        begin
            cx  <= 0;
            col <= col + 1;
        end
        else
            cx <= cx + 1;
    end

    // Row counter: changes after the last active pixel of each line, while
    // the line is in horizontal blanking. It restarts on the line before
    // the grid's top edge, and otherwise steps once per line.
    reg [4:0] row = 0;      // 0..31
    reg [5:0] cy  = 0;      // line within the cell, 0..CELL_H-1

    always @(posedge clk)
    begin
        if (x == width - 1)
        begin
            if (y == Y_BEFORE)
            begin
                row <= 0;
                cy  <= 0;
            end
            else if (cy == CELL_H - 1)
            begin
                cy  <= 0;
                row <= row + 1;
            end
            else
                cy <= cy + 1;
        end
    end

    wire [3:0] red   = {row[4], col[6:4]};
    wire [3:0] green = row[3:0];
    wire [3:0] blue  = col[3:0];

    wire in_grid = (x >= LEFT) && (x < LEFT + GRID_W) &&
                   (y >= TOP)  && (y < TOP + GRID_H);

    always @*
    begin
        if (in_grid)
            rgb = {red, green, blue};
        else
            rgb = 12'h000;
    end

endmodule
