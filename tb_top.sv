`timescale 1ns/1ns

module tb_top;
  import uvm_pkg::*;
  import sram_params::*;
  import sram_pkg::*;   // needed even if unused here: registers sram_test

  logic clk = 0;
  always #5 clk = ~clk;

  sram_if bus (clk);

  sram #(.ADDR_W(ADDR_W), .DATA_W(DATA_W)) dut (
    .clk   (clk),
    .en    (bus.en),
    .we    (bus.we),
    .be    (bus.be),
    .addr  (bus.addr),
    .wdata (bus.wdata),
    .rdata (bus.rdata)
  );

  initial begin
    // Classes cannot have ports, so they get the interface through config_db.
    uvm_config_db#(virtual sram_if)::set(null, "*", "vif", bus);
    run_test("sram_test");
  end
endmodule
