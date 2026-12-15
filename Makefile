SOURCES = vga.v colorbars.v colors.v gradients.v image.v
HEADERS = vga_timing.vh

# Picture for the image pattern. Any image Pillow can read works; it is
# scaled and cropped to 80 x 64. image.hex is committed too, so building
# needs Python and Pillow only when the image changes.
IMAGE = image.png
IMAGE_HEX = image.hex

# Timing target for place and route. 108 MHz is the 1280x1024 pixel clock,
# the fastest of the resolutions; nextpnr stops with an error if the design
# can't run that fast.
FREQ_MHZ = 108

# Simulation tests: each sim/tb_<name>.v is a self-checking testbench that
# prints PASS, or stops with an error on any failure. Each runs at every
# resolution: 640x480 (vga), 800x600 (svga), 1024x768 (xga) and
# 1280x1024 (sxga). Every test/resolution pair is its own target, so
# "make -j test" runs them in parallel.
TESTS = colors colorbars gradients image vga
RESOLUTIONS = vga svga xga sxga
SIM_BUILD = sim/build
SIM_LIBS = sim/sb_pll40_core_stub.v

# Simulator: verilator (default) compiles each testbench to a program, which
# runs the tests about 50 times faster than Icarus Verilog. icarus
# ("make test SIM=icarus") is slower but models unknown (X) values, which
# Verilator doesn't, so it can catch uninitialised signals.
SIM ?= verilator

# Verilator's lint and style warnings (mostly mixed widths in comparisons
# with constants) are off; any other warning stops the build.
VERILATOR_FLAGS = --binary --timing --quiet -MAKEFLAGS "-s --no-print-directory" -Wno-lint -Wno-style -I.

# Keep each parallel test's output together.
MAKEFLAGS += --output-sync=target

all: prog

vga.json: $(SOURCES) $(HEADERS) $(IMAGE_HEX)
	yosys -q -p 'synth_ice40 -top vga -json vga.json' $(SOURCES)

vga.txt: vga.json vga.pcf
	nextpnr-ice40 -q --hx1k --package tq144 --freq $(FREQ_MHZ) --json vga.json --pcf vga.pcf --asc vga.txt

$(IMAGE_HEX): $(IMAGE) tools/img2hex.py
	python3 tools/img2hex.py $(IMAGE) $@

vga.bin: vga.txt
	icepack vga.txt vga.bin

prog: vga.bin
	iceprog vga.bin

# Run every simulation test at every resolution; stops at the first failure.
test: $(foreach t,$(TESTS),$(foreach r,$(RESOLUTIONS),run-$(t)-$(r)))
	@echo "All $(words $(TESTS)) simulation tests passed at all $(words $(RESOLUTIONS)) resolutions."

# Run one test at every resolution, e.g. "make test-colors".
test-%: run-%-vga run-%-svga run-%-xga run-%-sxga
	@true

# Compile and run rules for one resolution: $(1) = name, $(2) = RESOLUTION.
# "make run-colors-xga" runs one test at one resolution.
define SIM_RULES
$(SIM_BUILD)/icarus/tb_%-$(1).vvp: sim/tb_%.v $(SOURCES) $(HEADERS) $(SIM_LIBS)
	@mkdir -p $$(@D)
	iverilog -Wall -Wno-timescale -I . -Ptb_$$*.RESOLUTION=$(2) -o $$@ $$< $(SOURCES) $(SIM_LIBS)

$(SIM_BUILD)/verilator/tb_%-$(1)/Vtb: sim/tb_%.v $(SOURCES) $(HEADERS) $(SIM_LIBS)
	@mkdir -p $$(@D)
	verilator $(VERILATOR_FLAGS) -GRESOLUTION=$(2) --top-module tb_$$* -Mdir $$(@D) -o Vtb $$< $(SOURCES) $(SIM_LIBS)

ifeq ($(SIM),icarus)
run-%-$(1): $(SIM_BUILD)/icarus/tb_%-$(1).vvp $(IMAGE_HEX)
	vvp -n $$<
else
run-%-$(1): $(SIM_BUILD)/verilator/tb_%-$(1)/Vtb $(IMAGE_HEX)
	$$< +verilator+quiet
endif
endef

$(eval $(call SIM_RULES,vga,0))
$(eval $(call SIM_RULES,svga,1))
$(eval $(call SIM_RULES,xga,2))
$(eval $(call SIM_RULES,sxga,3))

# Video of what a monitor would show, rendered from the full design by
# simulation (sim/video_monitor.cpp) and encoded with ffmpeg. "make video"
# makes vga-sxga.mp4 at the default 1280x1024; "make video-xga" and so on
# make the other resolutions. The video runs at 60 fps and shows
# VIDEO_CYCLES trips round the four patterns, each 1,200 frames (4 patterns
# x FRAMES_PER_PATTERN, 300 by default in vga.v); set VIDEO_FRAMES instead
# for an exact number of frames. The design is simulated as it is in vga.v,
# apart from RESOLUTION.
VIDEO_CYCLES ?= 3
VIDEO_FRAMES ?= $(shell expr $(VIDEO_CYCLES) \* 1200)
VIDEO_SIZE_vga  = 640x480
VIDEO_SIZE_svga = 800x600
VIDEO_SIZE_xga  = 1024x768
VIDEO_SIZE_sxga = 1280x1024

video: video-sxga

video-%: vga-%.mp4
	@true

# The simulation feeds ffmpeg through a pipe; bash's pipefail makes a failed
# simulation fail the target, and a failed target's video is deleted.
vga-%.mp4: SHELL = /bin/bash
.DELETE_ON_ERROR:

# Holds the frame count, and changes only when it does, so the videos are
# made again after a change to VIDEO_CYCLES or VIDEO_FRAMES.
$(SIM_BUILD)/video-frames: FORCE
	@mkdir -p $(@D)
	@echo $(VIDEO_FRAMES) | cmp -s - $@ || echo $(VIDEO_FRAMES) > $@

FORCE:

define VIDEO_RULES
$(SIM_BUILD)/video-$(1)/Vvideo: sim/video_monitor.cpp $(SOURCES) $(HEADERS) $(SIM_LIBS)
	@mkdir -p $$(@D)
	verilator --cc --exe --build -O3 --quiet --timescale 1ns/1ps -Wno-lint -Wno-style -I. \
		-MAKEFLAGS "-s --no-print-directory" -CFLAGS "-O2 -DRESOLUTION=$(2)" \
		-GRESOLUTION=$(2) --top-module vga -Mdir $$(@D) -o Vvideo \
		sim/video_monitor.cpp $(SOURCES) $(SIM_LIBS)

vga-$(1).mp4: $(SIM_BUILD)/video-$(1)/Vvideo $(IMAGE_HEX) $(SIM_BUILD)/video-frames
	set -o pipefail; $$< $(VIDEO_FRAMES) | ffmpeg -hide_banner -loglevel error -y \
		-f rawvideo -pix_fmt rgb24 -s $(VIDEO_SIZE_$(1)) -r 60 -i - \
		-c:v libx264 -preset medium -crf 16 -pix_fmt yuv420p -movflags +faststart $$@
endef

$(eval $(call VIDEO_RULES,vga,0))
$(eval $(call VIDEO_RULES,svga,1))
$(eval $(call VIDEO_RULES,xga,2))
$(eval $(call VIDEO_RULES,sxga,3))

clean:
	rm -f vga.json vga.txt vga.bin
	rm -rf $(SIM_BUILD)
	rm -f vga-vga.mp4 vga-svga.mp4 vga-xga.mp4 vga-sxga.mp4

.PHONY: all prog test video clean FORCE
.SECONDARY:
