// adapted from NERP demo vga640x480.v

module vga(
	input wire pclk,		//pll clock: 25.13MHz
	output wire hsync,		//horizontal sync out
	output wire vsync,		//vertical sync out
    output wire [11:0] rgb,	// [11:8] red, [7:4] green, [3:0] blue
	output wire D1,
	output wire D2,
	output wire D3,
	output wire D4,
	output wire D5,
	);

wire clk;

// Counter reset, tied low internally so it can't float. The iCE40's
// registers start at 0 after configuration, so no external reset is needed.
wire clr = 1'b0;

  SB_PLL40_CORE #(.FEEDBACK_PATH("SIMPLE"),
                  .PLLOUT_SELECT("GENCLK"),
                  .DIVR(4'b0001),
                  .DIVF(7'b1000010),
                  .DIVQ(3'b100),
                  .FILTER_RANGE(3'b001),
                 ) uut (
                         .REFERENCECLK(pclk),
                         .PLLOUTCORE(clk),
                         .LOCK(D5),
                         .RESETB(1'b1),
                         .BYPASS(1'b0)
                        );

// video structure constants
parameter hpixels = 800; // horizontal pixels per line
parameter vlines = 521; // vertical lines per frame
parameter hpulse = 96; 	// hsync pulse length
parameter vpulse = 2; 	// vsync pulse length
// parameter hbp = 144; 	// end of horizontal back porch
// parameter hfp = 784; 	// beginning of horizontal front porch
// parameter vbp = 31; 		// end of vertical back porch
// parameter vfp = 511; 	// beginning of vertical front porch
// active horizontal video is therefore: 784 - 144 = 640
// active vertical video is therefore: 511 - 31 = 480

// registers for storing the horizontal & vertical counters
reg [9:0] hc;
reg [9:0] vc;

always @(posedge clk or posedge clr)
begin
	// reset condition
	if (clr == 1)
	begin
		hc <= 0;
		vc <= 0;
	end
	else
	begin
		// keep counting until the end of the line
		if (hc < hpixels - 1)
			hc <= hc + 1;
		else
		// When we hit the end of the line, reset the horizontal
		// counter and increment the vertical counter.
		// If vertical counter is at the end of the frame, then
		// reset that one too.
		begin
			hc <= 0;
			if (vc < vlines - 1)
				vc <= vc + 1;
			else
				vc <= 0;
		end

	end
end

assign hsync = (hc < hpulse) ? 0:1;
assign vsync = (vc < vpulse) ? 0:1;

// Test patterns: 0 = colors (all 4096 colours), 1 = colorbars, 2 = gradients.
// PATTERN 0-2 shows that pattern only. PATTERN 3 cycles through all three,
// changing every SECONDS_PER_PATTERN seconds at the end of a frame so the
// picture never tears mid-screen. LEDs D1-D3 show which pattern is on.
parameter PATTERN = 3;
parameter SECONDS_PER_PATTERN = 5;
parameter FRAMES_PER_PATTERN = SECONDS_PER_PATTERN * 60;   // ~60.3 Hz frame rate

wire [11:0] rgb_colors, rgb_gradients;
wire [5:0] rgb_bars6;

colors    #(.hbp(144), .hfp(784), .vbp(31), .vfp(511)) pat0(vc, hc, rgb_colors);
colorbars #(.hbp(144), .hfp(784), .vbp(31), .vfp(511)) pat1(vc, hc, rgb_bars6);
gradients #(.hbp(144), .hfp(784), .vbp(31), .vfp(511)) pat2(vc, hc, rgb_gradients);

// colorbars produces 2 bits per channel; repeat each 2-bit value to fill
// 4 bits (e.g. 2'b11 -> 4'b1111) so full-scale colours reach full brightness.
wire [11:0] rgb_bars = {rgb_bars6[5:4], rgb_bars6[5:4],
                        rgb_bars6[3:2], rgb_bars6[3:2],
                        rgb_bars6[1:0], rgb_bars6[1:0]};

reg [1:0] sel = (PATTERN < 3) ? PATTERN : 0;
reg [15:0] frames = 0;
wire end_of_frame = (hc == hpixels - 1) && (vc == vlines - 1);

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

assign rgb = (sel == 0) ? rgb_colors :
             (sel == 1) ? rgb_bars :
                          rgb_gradients;

assign D1 = (sel == 0);
assign D2 = (sel == 1);
assign D3 = (sel == 2);
assign D4 = 0;

endmodule

