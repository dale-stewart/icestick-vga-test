// Video timing for the selected resolution. Include this inside a module
// that declares a RESOLUTION parameter:
//
//   RESOLUTION 0 =  640 x 480  (VGA)  @ 60.3 Hz, 25.125 MHz, syncs active low
//   RESOLUTION 1 =  800 x 600  (SVGA) @ 59.9 Hz, 39.75 MHz,  syncs active high
//   RESOLUTION 2 = 1024 x 768  (XGA)  @ 60.2 Hz, 65.25 MHz,  syncs active low
//   RESOLUTION 3 = 1280 x 1024 (SXGA) @ 60.0 Hz, 108 MHz,    syncs active high
//
// SVGA, XGA and SXGA use the VESA 60 Hz timings. The pixel clocks are the
// nearest the iCE40 PLL can make from 12 MHz (see vga.v).
//
// The pixel counter hc runs 0..HPIXELS-1 and the line counter vc runs
// 0..VLINES-1. Each line and frame starts with the sync pulse, followed by
// the back porch, the active area and the front porch:
//
//   0 .. HPULSE-1    sync pulse          0 .. VPULSE-1   sync pulse
//   HPULSE .. HBP-1  back porch          VPULSE .. VBP-1 back porch
//   HBP .. HFP-1     active pixels       VBP .. VFP-1    active lines
//   HFP .. HPIXELS-1 front porch         VFP .. VLINES-1 front porch

//                                        SXGA                      XGA                      SVGA    VGA
localparam HPIXELS = (RESOLUTION == 3) ? 1688 : (RESOLUTION == 2) ? 1344 : (RESOLUTION == 1) ? 1056 : 800;  // pixels per line
localparam HPULSE  = (RESOLUTION == 3) ?  112 : (RESOLUTION == 2) ?  136 : (RESOLUTION == 1) ?  128 :  96;  // hsync pulse width
localparam HBP     = (RESOLUTION == 3) ?  360 : (RESOLUTION == 2) ?  296 : (RESOLUTION == 1) ?  216 : 144;  // first active pixel
localparam HFP     = (RESOLUTION == 3) ? 1640 : (RESOLUTION == 2) ? 1320 : (RESOLUTION == 1) ? 1016 : 784;  // first pixel after the active area
localparam VLINES  = (RESOLUTION == 3) ? 1066 : (RESOLUTION == 2) ?  806 : (RESOLUTION == 1) ?  628 : 521;  // lines per frame
localparam VPULSE  = (RESOLUTION == 3) ?    3 : (RESOLUTION == 2) ?    6 : (RESOLUTION == 1) ?    4 :   2;  // vsync pulse width
localparam VBP     = (RESOLUTION == 3) ?   41 : (RESOLUTION == 2) ?   35 : (RESOLUTION == 1) ?   27 :  31;  // first active line
localparam VFP     = (RESOLUTION == 3) ? 1065 : (RESOLUTION == 2) ?  803 : (RESOLUTION == 1) ?  627 : 511;  // first line after the active area
localparam SYNC_ACTIVE_HIGH = (RESOLUTION == 3) || (RESOLUTION == 1);
