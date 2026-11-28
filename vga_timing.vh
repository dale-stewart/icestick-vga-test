// Video timing for the selected resolution. Include this inside a module
// that declares a RESOLUTION parameter:
//
//   RESOLUTION 0 =  640 x 480  @ 60.3 Hz, 25.125 MHz pixel clock, syncs active low
//   RESOLUTION 1 = 1280 x 1024 @ 60.0 Hz, 108 MHz pixel clock,   syncs active high (VESA SXGA)
//
// The pixel counter hc runs 0..HPIXELS-1 and the line counter vc runs
// 0..VLINES-1. Each line and frame starts with the sync pulse, followed by
// the back porch, the active area and the front porch:
//
//   0 .. HPULSE-1   sync pulse          0 .. VPULSE-1   sync pulse
//   HPULSE .. HBP-1 back porch          VPULSE .. VBP-1 back porch
//   HBP .. HFP-1    active pixels       VBP .. VFP-1    active lines
//   HFP .. HPIXELS-1 front porch        VFP .. VLINES-1 front porch

localparam HPIXELS = (RESOLUTION == 1) ? 1688 :  800;   // pixels per line
localparam HPULSE  = (RESOLUTION == 1) ?  112 :   96;   // hsync pulse width
localparam HBP     = (RESOLUTION == 1) ?  360 :  144;   // first active pixel
localparam HFP     = (RESOLUTION == 1) ? 1640 :  784;   // first pixel after the active area
localparam VLINES  = (RESOLUTION == 1) ? 1066 :  521;   // lines per frame
localparam VPULSE  = (RESOLUTION == 1) ?    3 :    2;   // vsync pulse width
localparam VBP     = (RESOLUTION == 1) ?   41 :   31;   // first active line
localparam VFP     = (RESOLUTION == 1) ? 1065 :  511;   // first line after the active area
localparam SYNC_ACTIVE_HIGH = (RESOLUTION == 1);
