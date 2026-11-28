// All 4096 colours (4 bits per channel) on one screen.
//
// The active area is a grid of 128 x 32 cells, so every pixel belongs to
// exactly one cell:
//
//   640 x 480:   cells 5 pixels wide, 15 lines tall
//   1280 x 1024: cells 10 pixels wide, 32 lines tall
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
// counters: x steps by one each clock, is 2047 (-1) on the pixel before the
// active area and >= width after it; y does the same per line. The cell
// column and row come from small counters that step in lock-step with x
// and y, rather than from dividing x and y, which is too slow at the
// 108 MHz SXGA pixel clock.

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

    localparam CELL_W = width / 128;    // pixels per cell
    localparam CELL_H = height / 32;    // lines per cell

    // Column counter: restarts on the clock edge where x becomes 0, so col
    // and cx always describe the pixel x is on.
    reg [6:0] col = 0;      // 0..127
    reg [4:0] cx  = 0;      // pixel within the cell, 0..CELL_W-1

    always @(posedge clk)
    begin
        if (x == 11'h7ff)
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
    // the first active line (y = 2047), and otherwise steps once per line.
    reg [4:0] row = 0;      // 0..31
    reg [5:0] cy  = 0;      // line within the cell, 0..CELL_H-1

    always @(posedge clk)
    begin
        if (x == width - 1)
        begin
            if (y == 11'h7ff)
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

    wire active = (x < width) && (y < height);

    always @*
    begin
        if (active)
            rgb = {red, green, blue};
        else
            rgb = 12'h000;
    end

endmodule
