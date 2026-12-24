// Single-port synchronous SRAM with one write-enable bit per byte.
module sram #(
  parameter int ADDR_W = 6,
  parameter int DATA_W = 32            // must be a multiple of 8
) (
  input  logic                clk,
  input  logic                en,      // nothing happens when en is 0
  input  logic                we,      // 1 = write, 0 = read
  input  logic [DATA_W/8-1:0] be,      // be[i] = 1 writes byte i
  input  logic [ADDR_W-1:0]   addr,
  input  logic [DATA_W-1:0]   wdata,
  output logic [DATA_W-1:0]   rdata
);

  logic [DATA_W-1:0] mem [2**ADDR_W];

  // There is no reset: a real SRAM powers up with unknown contents.
  always_ff @(posedge clk) begin
    if (en && we) begin
      for (int i = 0; i < DATA_W/8; i++)
        if (be[i]) mem[addr][8*i +: 8] <= wdata[8*i +: 8];
    end
    // rdata changes only on a read, so it holds its value otherwise.
    if (en && !we) rdata <= mem[addr];
  end

endmodule
