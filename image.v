// Image test pattern: an 80 x 64 picture of 12-bit pixels held in the
// iCE40's block RAM, each pixel shown as a square tile.
//
// 80 x 64 x 12 bits = 61,440 bits, which Yosys builds from 15 of the HX1K's
// 16 RAM blocks (each set up as 1024 x 4). The contents are loaded from
// FILE (image.hex, made from image.png by tools/img2hex.py) when the FPGA
// is configured.
//
// The tile size is the largest whole number of pixels that fits both ways,
// so the picture keeps its shape, centred with a black border:
//
//   640 x 480:   7 x 7 tiles,   40-pixel border left and right, 16 lines top and bottom
//   800 x 600:   9 x 9 tiles,   40-pixel border left and right, 12 lines top and bottom
//   1024 x 768:  12 x 12 tiles, 32-pixel border left and right
//   1280 x 1024: 16 x 16 tiles, no border
//
// x and y are the position within the active area (see vga.v). As in
// colors.v, the RAM address comes from counters that step in lock-step with
// x and y rather than from multiplying and dividing them, which would be too
// slow at 108 MHz.
//
// The RAM read is registered, so rgb is one clock behind x and y: it is the
// colour of the pixel x and y were on at the previous clock edge. vga.v
// uses it in place of the first output register stage.

module image
   #(
    parameter width  = 640,         // active pixels per line
    parameter height = 480,         // active lines per frame
    parameter FILE   = "image.hex"  // 5120 words, row by row from the top-left
    )
    (
    input clk,
    input [10:0] x,
    input [10:0] y,
    output [11:0] rgb               // [11:8] red, [7:4] green, [3:0] blue
    );

    localparam COLS = 80, ROWS = 64;
    localparam TILE = (width / COLS < height / ROWS) ? width / COLS : height / ROWS;
    localparam GRID_W = COLS * TILE;
    localparam GRID_H = ROWS * TILE;
    localparam LEFT   = (width - GRID_W) / 2;
    localparam TOP    = (height - GRID_H) / 2;

    // x and y one before the picture starts (2047 = -1 when there's no border)
    localparam [10:0] X_BEFORE = (LEFT + 2047) % 2048;
    localparam [10:0] Y_BEFORE = (TOP + 2047) % 2048;

    reg [11:0] mem [0:COLS * ROWS - 1];
    initial $readmemh(FILE, mem);

    // Row: line_addr is the address of the first pixel of the current image
    // row. It changes after the last active pixel of each line, while the
    // line is in horizontal blanking: back to 0 on the line before the
    // picture's top edge, otherwise on by one row every TILE lines.
    reg [12:0] line_addr = 0;
    reg [4:0]  ty = 0;              // line within the tile, 0..TILE-1

    always @(posedge clk)
    begin
        if (x == width - 1)
        begin
            if (y == Y_BEFORE)
            begin
                line_addr <= 0;
                ty        <= 0;
            end
            else if (ty == TILE - 1)
            begin
                line_addr <= line_addr + COLS;
                ty        <= 0;
            end
            else
                ty <= ty + 1;
        end
    end

    // Column: addr restarts at line_addr on the clock edge where x reaches
    // the picture's left edge, so it always addresses the pixel x is on,
    // and moves on by one every TILE pixels. Outside the picture it runs
    // past the row (or the end of the memory), but the colour is blanked
    // there.
    reg [12:0] addr = 0;
    reg [4:0]  tx = 0;              // pixel within the tile, 0..TILE-1

    always @(posedge clk)
    begin
        if (x == X_BEFORE)
        begin
            addr <= line_addr;
            tx   <= 0;
        end
        else if (tx == TILE - 1)
        begin
            addr <= addr + 1;
            tx   <= 0;
        end
        else
            tx <= tx + 1;
    end

    wire in_grid = (x >= LEFT) && (x < LEFT + GRID_W) &&
                   (y >= TOP)  && (y < TOP + GRID_H);

    // RAM read, with in_grid delayed to match
    reg [11:0] pixel;
    reg        in_grid_q = 0;

    always @(posedge clk)
    begin
        pixel     <= mem[addr];
        in_grid_q <= in_grid;
    end

    assign rgb = in_grid_q ? pixel : 12'h000;

endmodule
