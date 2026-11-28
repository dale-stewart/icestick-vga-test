SOURCES = vga.v colorbars.v colors.v gradients.v

# Simulation tests: each sim/tb_<name>.v is a self-checking testbench that
# prints PASS, or stops with an error on any failure.
TESTS = colors colorbars gradients vga
SIM_BUILD = sim/build

all: prog

vga.json: $(SOURCES)
	yosys -q -p 'synth_ice40 -top vga -json vga.json' $(SOURCES)

vga.txt: vga.json vga.pcf
	nextpnr-ice40 -q --hx1k --package tq144 --json vga.json --pcf vga.pcf --asc vga.txt

vga.bin: vga.txt
	icepack vga.txt vga.bin

prog: vga.bin
	iceprog vga.bin

# Run every simulation test; stops at the first failure.
test: $(addprefix test-,$(TESTS))
	@echo "All $(words $(TESTS)) simulation tests passed."

# Run one test, e.g. "make test-colors".
test-%: $(SIM_BUILD)/tb_%.vvp
	vvp -n $<

$(SIM_BUILD)/tb_%.vvp: sim/tb_%.v $(SOURCES) sim/sb_pll40_core_stub.v | $(SIM_BUILD)
	iverilog -Wall -Wno-timescale -o $@ $< $(SOURCES) sim/sb_pll40_core_stub.v

$(SIM_BUILD):
	mkdir -p $@

clean:
	rm -f vga.json vga.txt vga.bin
	rm -rf $(SIM_BUILD)

.PHONY: all prog test clean
.SECONDARY:
