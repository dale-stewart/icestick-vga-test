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

clean:
	rm -f vga.json vga.txt vga.bin
	rm -rf $(SIM_BUILD)

.PHONY: all prog test clean
.SECONDARY:
