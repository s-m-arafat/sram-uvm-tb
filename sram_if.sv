interface sram_if (input logic clk);
  import sram_params::*;

  logic              en;
  logic              we;
  logic [BE_W-1:0]   be;
  logic [ADDR_W-1:0] addr;
  logic [DATA_W-1:0] wdata;
  logic [DATA_W-1:0] rdata;

  // Start idle, because there is no reset to do it for us.
  initial en = 0;

  // The scoreboard only looks at rdata after a read. This covers the rest:
  // after a clock without a read, rdata must still have its old value.
  rdata_holds: assert property (@(posedge clk) !(en && !we) |=> $stable(rdata))
    else $error("rdata changed without a read");
endinterface
