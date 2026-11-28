SOURCES = vga.v colorbars.v colors.v gradients.v
HEADERS = vga_timing.vh

# Timing target for place and route. 108 MHz is the 1280x1024 pixel clock,
# the faster of the two resolutions; nextpnr stops with an error if the
# design can't run that fast.
FREQ_MHZ = 108

# Simulation tests: each sim/tb_<name>.v is a self-checking testbench that
# prints PASS, or stops with an error on any failure. Each runs at both
# resolutions: 640x480 (vga) and 1280x1024 (sxga).
TESTS = colors colorbars gradients vga
SIM_BUILD = sim/build
SIM_LIBS = sim/sb_pll40_core_stub.v

all: prog

vga.json: $(SOURCES) $(HEADERS)
	yosys -q -p 'synth_ice40 -top vga -json vga.json' $(SOURCES)

vga.txt: vga.json vga.pcf
	nextpnr-ice40 -q --hx1k --package tq144 --freq $(FREQ_MHZ) --json vga.json --pcf vga.pcf --asc vga.txt

vga.bin: vga.txt
	icepack vga.txt vga.bin

prog: vga.bin
	iceprog vga.bin

# Run every simulation test at both resolutions; stops at the first failure.
test: $(addprefix test-,$(TESTS))
	@echo "All $(words $(TESTS)) simulation tests passed at both resolutions."

# Run one test at both resolutions, e.g. "make test-colors".
test-%: $(SIM_BUILD)/tb_%-vga.vvp $(SIM_BUILD)/tb_%-sxga.vvp
	vvp -n $(SIM_BUILD)/tb_$*-vga.vvp
	vvp -n $(SIM_BUILD)/tb_$*-sxga.vvp

$(SIM_BUILD)/tb_%-vga.vvp: sim/tb_%.v $(SOURCES) $(HEADERS) $(SIM_LIBS) | $(SIM_BUILD)
	iverilog -Wall -Wno-timescale -I . -Ptb_$*.RESOLUTION=0 -o $@ $< $(SOURCES) $(SIM_LIBS)

$(SIM_BUILD)/tb_%-sxga.vvp: sim/tb_%.v $(SOURCES) $(HEADERS) $(SIM_LIBS) | $(SIM_BUILD)
	iverilog -Wall -Wno-timescale -I . -Ptb_$*.RESOLUTION=1 -o $@ $< $(SOURCES) $(SIM_LIBS)

$(SIM_BUILD):
	mkdir -p $@

clean:
	rm -f vga.json vga.txt vga.bin
	rm -rf $(SIM_BUILD)

.PHONY: all prog test clean
.SECONDARY:
