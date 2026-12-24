// One place for the sizes, shared by the interface, the classes and the DUT.
// The Makefile overrides them with +define+SRAM_DATA_W=16 and so on.
`ifndef SRAM_ADDR_W
  `define SRAM_ADDR_W 6
`endif
`ifndef SRAM_DATA_W
  `define SRAM_DATA_W 32
`endif

package sram_params;
  localparam int ADDR_W = `SRAM_ADDR_W;
  localparam int DATA_W = `SRAM_DATA_W;
  localparam int BE_W   = DATA_W / 8;
  localparam int DEPTH  = 2 ** ADDR_W;
endpackage
