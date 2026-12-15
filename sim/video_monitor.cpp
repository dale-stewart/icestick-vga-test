// Video capture harness: renders what a monitor would show from the full
// design (vga.v, with the pass-through PLL stub).
//
// Verilator compiles this together with the design (see "make video" in the
// Makefile). It drives the pixel clock and, like a monitor, uses only the
// output pins: it finds each line and frame from the leading edges of hsync
// and vsync, then keeps the active area of every frame and writes it to
// stdout as raw 8-bit RGB (rgb24), for ffmpeg to encode. Each 4-bit colour
// level is scaled to 8 bits (x 17).
//
// The timing is written out here from the VESA modes, independently of
// vga_timing.vh, as in tb_vga.v. RESOLUTION (0 = 640x480, 1 = 800x600,
// 2 = 1024x768, 3 = 1280x1024) is set from the Makefile, and must match the
// design's RESOLUTION parameter.
//
// Usage: Vvideo FRAMES > frames.rgb
// Progress goes to stderr every 300 frames.

#include "Vvga.h"
#include "verilated.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>

#ifndef RESOLUTION
#define RESOLUTION 3
#endif

struct Mode {
    int h_sync, h_back, h_active;   // pixels
    int v_sync, v_back, v_active;   // lines
    bool sync_high;                 // sync pulse polarity
};

static const Mode MODES[4] = {
    {  96,  48,  640, 2, 29,  480, false },   // 640x480
    { 128,  88,  800, 4, 23,  600, true  },   // 800x600
    { 136, 160, 1024, 6, 29,  768, false },   // 1024x768
    { 112, 248, 1280, 3, 38, 1024, true  },   // 1280x1024
};

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 2 || atol(argv[1]) <= 0) {
        fprintf(stderr, "usage: %s FRAMES > frames.rgb\n", argv[0]);
        return 1;
    }
    const long frames = atol(argv[1]);
    const Mode& m = MODES[RESOLUTION];
    const int x0 = m.h_sync + m.h_back;     // first active pixel after the hsync edge
    const int y0 = m.v_sync + m.v_back;     // first active line after the vsync edge
    const int w = m.h_active, h = m.v_active;

    Vvga* top = new Vvga;
    std::vector<uint8_t> frame(size_t(w) * h * 3, 0);

    int px = -1, line = -1;         // position since the last sync edges; -1 until seen
    bool prev_h = false, prev_v = false;
    long written = 0;

    top->pclk = 0;
    top->eval();
    while (written < frames) {
        top->pclk = 1;
        top->eval();

        // The outputs are registered, so read them just after the rising edge.
        const bool hs = top->hsync == m.sync_high;   // true during the pulse
        const bool vs = top->vsync == m.sync_high;
        const bool h_edge = hs && !prev_h;
        const bool v_edge = vs && !prev_v;
        prev_h = hs;
        prev_v = vs;

        if (h_edge)
            px = 0;
        else if (px >= 0)
            px++;
        if (v_edge)
            line = 0;
        else if (h_edge && line >= 0)
            line++;

        const int x = px - x0, y = line - y0;
        if (line >= 0 && x >= 0 && x < w && y >= 0 && y < h) {
            const unsigned c = top->rgb;
            uint8_t* p = &frame[(size_t(y) * w + x) * 3];
            p[0] = ((c >> 8) & 15) * 17;
            p[1] = ((c >> 4) & 15) * 17;
            p[2] = (c & 15) * 17;
            if (x == w - 1 && y == h - 1) {     // last active pixel: frame done
                if (fwrite(frame.data(), 1, frame.size(), stdout) != frame.size()) {
                    fprintf(stderr, "write failed after %ld frames\n", written);
                    return 1;
                }
                if (++written % 300 == 0)
                    fprintf(stderr, "frame %ld of %ld\n", written, frames);
            }
        }

        top->pclk = 0;
        top->eval();
    }

    fflush(stdout);
    top->final();
    delete top;
    return 0;
}
