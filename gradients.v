// 16-step gradient test pattern for 4-bit-per-channel output.
//
// The active area is split into four equal horizontal bands: red, green,
// blue and grey. Each band is a 16-step ramp from level 0 to 15, centred
// with a black margin each side. The step width is the largest power of two
// no more than width / 20, so each step is a simple shift of x:
//
//   640 x 480:   32-pixel steps,  64-pixel margins, 120-line bands
//   800 x 600:   32-pixel steps, 144-pixel margins, 150-line bands
//   1024 x 768:  32-pixel steps, 256-pixel margins, 192-line bands
//   1280 x 1024: 64-pixel steps, 128-pixel margins, 256-line bands
//
// Every step should look distinct; uneven or repeated steps point to a
// missing or swapped colour bit.
//
// x and y are the position within the active area (see vga.v); outside it
// they are >= width or >= height.

module gradients
   #(
    parameter width  = 640,     // active pixels per line
    parameter height = 480      // active lines per frame
    )
    (
    input [10:0] x,
    input [10:0] y,
    output reg [11:0] rgb       // [11:8] red, [7:4] green, [3:0] blue
    );

    localparam STEP_SHIFT = (width / 20 >= 64) ? 6 :
                            (width / 20 >= 32) ? 5 : 4;
    localparam STEP   = 1 << STEP_SHIFT;
    localparam MARGIN = (width - 16 * STEP) / 2;
    localparam BAND   = height / 4;

    wire [10:0] ramp_x = x - MARGIN;        // 0..16*STEP-1 inside the ramp
    wire [3:0]  level = ramp_x >> STEP_SHIFT;

    wire in_ramp = (x >= MARGIN) && (x < width - MARGIN) && (y < height);

    always @*
    begin
        rgb = 12'h000;
        if (in_ramp)
        begin
            if (y < 1 * BAND)
                rgb = {level, 4'h0, 4'h0};      // red
            else if (y < 2 * BAND)
                rgb = {4'h0, level, 4'h0};      // green
            else if (y < 3 * BAND)
                rgb = {4'h0, 4'h0, level};      // blue
            else
                rgb = {level, level, level};    // grey
        end
    end

endmodule
