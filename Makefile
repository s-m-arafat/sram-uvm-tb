UVM_HOME ?= ../../tools/uvm/src
ADDR_W   ?= 6
DATA_W   ?= 32
SEED     ?= 1
# Point RTL at a broken copy of sram.sv to see the testbench catch the bug.
RTL      ?= sram.sv

SRC = sram_params.sv $(RTL) sram_if.sv sram_pkg.sv tb_top.sv

.PHONY: all run clean

# Two sizes, to show that nothing is fixed to 32 bits.
all:
	$(MAKE) run ADDR_W=6 DATA_W=32
	$(MAKE) run ADDR_W=8 DATA_W=16

# Always rebuilds, because the sizes are fixed at compile time.
# --timescale gives the UVM files the same time unit as tb_top.
run:
	rm -rf obj_dir
	verilator --binary -j 3 --timing --assert --timescale 1ns/1ns \
	  -Wno-fatal -Wno-lint -Wno-style \
	  +define+UVM_NO_DPI +define+SRAM_ADDR_W=$(ADDR_W) +define+SRAM_DATA_W=$(DATA_W) \
	  +incdir+$(UVM_HOME) $(UVM_HOME)/uvm_pkg.sv $(SRC) \
	  --top-module tb_top -CFLAGS -O0 -o sim > build.log 2>&1 || { tail -30 build.log; exit 1; }
	./obj_dir/sim +verilator+seed+$(SEED) > sim.log 2>&1 || { tail -30 sim.log; exit 1; }
	@grep -E 'SCB|COV|UVM_ERROR :|UVM_FATAL :' sim.log | tail -20
# A UVM simulation exits with 0 even after UVM_ERROR, so check the summary.
# A run that stops early has no summary, and that fails here too.
	@grep -q 'UVM_ERROR : *0$$' sim.log && grep -q 'UVM_FATAL : *0$$' sim.log \
	  && echo "PASS ADDR_W=$(ADDR_W) DATA_W=$(DATA_W) SEED=$(SEED)" \
	  || { echo "FAIL ADDR_W=$(ADDR_W) DATA_W=$(DATA_W) SEED=$(SEED)"; exit 1; }

clean:
	rm -rf obj_dir build.log sim.log
