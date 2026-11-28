// adapted from NERP demo vga640x480.v

module vga(
	input wire pclk,		// 12 MHz oscillator
	output reg hsync,		// horizontal sync out
	output reg vsync,		// vertical sync out
	output reg [11:0] rgb,	// [11:8] red, [7:4] green, [3:0] blue
	output wire D1,
	output wire D2,
	output wire D3,
	output wire D4,
	output wire D5
	);

// Output resolution, all at about 60 Hz:
//   0 = 640x480 (VGA), 1 = 800x600 (SVGA), 2 = 1024x768 (XGA),
//   3 = 1280x1024 (SXGA)
// See vga_timing.vh for the timing of each.
parameter RESOLUTION = 3;

`include "vga_timing.vh"

wire clk;

// Counter reset, tied low internally so it can't float. The iCE40's
// registers start at 0 after configuration, so no external reset is needed.
wire clr = 1'b0;

// Pixel clock from the 12 MHz oscillator (settings from icepll):
//   12 MHz * (DIVF+1) / ((DIVR+1) * 2^DIVQ)
//   640x480:   12 * 67 / (2 * 16) = 25.125 MHz  (standard 25.175)
//   800x600:   12 * 53 / (1 * 16) = 39.75 MHz   (standard 40)
//   1024x768:  12 * 87 / (1 * 16) = 65.25 MHz   (standard 65)
//   1280x1024: 12 * 72 / (1 * 8)  = 108 MHz     (exact)
localparam [3:0] PLL_DIVR = (RESOLUTION == 3) ? 0  : (RESOLUTION == 2) ? 0  : (RESOLUTION == 1) ? 0  : 1;
localparam [6:0] PLL_DIVF = (RESOLUTION == 3) ? 71 : (RESOLUTION == 2) ? 86 : (RESOLUTION == 1) ? 52 : 66;
localparam [2:0] PLL_DIVQ = (RESOLUTION == 3) ? 3  : (RESOLUTION == 2) ? 4  : (RESOLUTION == 1) ? 4  : 4;

  SB_PLL40_CORE #(.FEEDBACK_PATH("SIMPLE"),
                  .PLLOUT_SELECT("GENCLK"),
                  .DIVR(PLL_DIVR),
                  .DIVF(PLL_DIVF),
                  .DIVQ(PLL_DIVQ),
                  .FILTER_RANGE(3'b001)
                 ) uut (
                         .REFERENCECLK(pclk),
                         .PLLOUTCORE(clk),
                         .LOCK(D5),
                         .RESETB(1'b1),
                         .BYPASS(1'b0)
                        );

// Pixel and line counters. hc counts pixels across each line from the start
// of the sync pulse; vc counts lines down each frame.
//
// x and y count the same pixels and lines, but relative to the top-left of
// the active area: x = hc - HBP and y = vc - VBP, wrapping modulo 2048. So
// x and y are 0 at the first active pixel and line, 2047 (-1) just before
// it, and always >= the active width or height outside the active area.
// The patterns use x and y directly, so they don't need a subtractor in the
// timing-critical path.
localparam [10:0] X_START = 2048 - HBP;    // x when hc = 0
localparam [10:0] Y_START = 2048 - VBP;    // y when vc = 0

reg [10:0] hc = 0;
reg [10:0] vc = 0;
reg [10:0] x = X_START;
reg [10:0] y = Y_START;

always @(posedge clk or posedge clr)
begin
	// reset condition
	if (clr == 1)
	begin
		hc <= 0;
		vc <= 0;
		x  <= X_START;
		y  <= Y_START;
	end
	else
	begin
		// keep counting until the end of the line
		if (hc < HPIXELS - 1)
		begin
			hc <= hc + 1;
			x  <= x + 1;
		end
		else
		// When we hit the end of the line, reset the horizontal
		// counter and increment the vertical counter.
		// If vertical counter is at the end of the frame, then
		// reset that one too.
		begin
			hc <= 0;
			x  <= X_START;
			if (vc < VLINES - 1)
			begin
				vc <= vc + 1;
				y  <= y + 1;
			end
			else
			begin
				vc <= 0;
				y  <= Y_START;
			end
		end

	end
end

localparam WIDTH  = HFP - HBP;     // active pixels per line
localparam HEIGHT = VFP - VBP;     // active lines per frame

// Test patterns: 0 = colors (all 4096 colours), 1 = colorbars, 2 = gradients.
// PATTERN 0-2 shows that pattern only. PATTERN 3 cycles through all three,
// changing every SECONDS_PER_PATTERN seconds at the end of a frame so the
// picture never tears mid-screen. LEDs D1-D3 show which pattern is on.
parameter PATTERN = 3;
parameter SECONDS_PER_PATTERN = 5;
parameter FRAMES_PER_PATTERN = SECONDS_PER_PATTERN * 60;   // every resolution runs at ~60 Hz

wire [11:0] rgb_colors, rgb_gradients;
wire [5:0] rgb_bars6;

colors    #(.width(WIDTH), .height(HEIGHT)) pat0(clk, x, y, rgb_colors);
colorbars #(.width(WIDTH), .height(HEIGHT)) pat1(x, y, rgb_bars6);
gradients #(.width(WIDTH), .height(HEIGHT)) pat2(x, y, rgb_gradients);

// colorbars produces 2 bits per channel; repeat each 2-bit value to fill
// 4 bits (e.g. 2'b11 -> 4'b1111) so full-scale colours reach full brightness.
wire [11:0] rgb_bars = {rgb_bars6[5:4], rgb_bars6[5:4],
                        rgb_bars6[3:2], rgb_bars6[3:2],
                        rgb_bars6[1:0], rgb_bars6[1:0]};

reg [1:0] sel = (PATTERN < 3) ? PATTERN : 0;
reg [15:0] frames = 0;
wire end_of_frame = (hc == HPIXELS - 1) && (vc == VLINES - 1);

always @(posedge clk)
begin
	if (PATTERN == 3 && end_of_frame)
	begin
		if (frames == FRAMES_PER_PATTERN - 1)
		begin
			frames <= 0;
			sel <= (sel == 2) ? 2'd0 : sel + 2'd1;
		end
		else
			frames <= frames + 1;
	end
end

// Two register stages between the counters and the pins, so each stage's
// logic fits in one 9.26 ns pixel at 108 MHz:
//   stage 1: register each pattern's colour and the sync pulse flags
//   stage 2: select the pattern and register the video outputs
// Registering the outputs also makes every colour and sync bit change on the
// same clock edge, so differing logic delays can't put glitches at colour
// edges. Colour and syncs are delayed equally (2 pixels), which the monitor
// can't see.
reg [11:0] colors_q, gradients_q;
reg [11:0] bars_q;
reg        hpulse_q, vpulse_q;

always @(posedge clk)
begin
	colors_q    <= rgb_colors;
	bars_q      <= rgb_bars;
	gradients_q <= rgb_gradients;
	hpulse_q    <= (hc < HPULSE);
	vpulse_q    <= (vc < VPULSE);
end

always @(posedge clk)
begin
	rgb   <= (sel == 0) ? colors_q :
	         (sel == 1) ? bars_q :
	                      gradients_q;
	hsync <= SYNC_ACTIVE_HIGH ? hpulse_q : !hpulse_q;
	vsync <= SYNC_ACTIVE_HIGH ? vpulse_q : !vpulse_q;
end

assign D1 = (sel == 0);
assign D2 = (sel == 1);
assign D3 = (sel == 2);
assign D4 = 0;

endmodule
