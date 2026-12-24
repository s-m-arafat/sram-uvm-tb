// All testbench classes, in the order the data flows:
// item -> sequences -> driver -> monitor -> scoreboard / coverage -> env -> test
package sram_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import sram_params::*;

  // One clock cycle on the SRAM port.
  class sram_item extends uvm_sequence_item;
    rand bit              en;
    rand bit              we;
    rand bit [BE_W-1:0]   be;
    rand bit [ADDR_W-1:0] addr;
    rand bit [DATA_W-1:0] wdata;
    logic    [DATA_W-1:0] rdata;   // filled in by the monitor, not random

    // Some cycles with en=0 but random we/addr/wdata: these must do nothing.
    constraint c_en { en dist {1 := 9, 0 := 1}; }

    `uvm_object_utils(sram_item)

    function new(string name = "sram_item");
      super.new(name);
    endfunction

    function string convert2string();
      return $sformatf("%s addr=%0h be=%b wdata=%h rdata=%h",
                       we ? "WRITE" : "READ", addr, be, wdata, rdata);
    endfunction
  endclass

  // Random traffic. Early reads often hit addresses that were never written.
  class random_seq extends uvm_sequence #(sram_item);
    `uvm_object_utils(random_seq)
    int unsigned count = 2000;

    function new(string name = "random_seq");
      super.new(name);
    endfunction

    task body();
      repeat (count) begin
        req = sram_item::type_id::create("req");
        start_item(req);
        if (!req.randomize()) `uvm_fatal("SEQ", "randomize failed")
        finish_item(req);
      end
    endtask
  endclass

  // Write every address, then read every address. Two separate passes, so an
  // address decoding bug (two addresses sharing one word) is visible.
  class sweep_seq extends uvm_sequence #(sram_item);
    `uvm_object_utils(sweep_seq)

    function new(string name = "sweep_seq");
      super.new(name);
    endfunction

    task body();
      for (int pass = 0; pass < 2; pass++)
        for (int a = 0; a < DEPTH; a++) begin
          req = sram_item::type_id::create("req");
          start_item(req);
          if (!req.randomize() with { en == 1; we == (pass == 0); be == '1; addr == a; })
            `uvm_fatal("SEQ", "randomize failed")
          finish_item(req);
        end
    endtask
  endclass

  // Write an address, then read it on the very next clock. Random traffic rarely
  // does this, so it could miss a design whose write lands one clock too late.
  class write_read_seq extends uvm_sequence #(sram_item);
    `uvm_object_utils(write_read_seq)

    function new(string name = "write_read_seq");
      super.new(name);
    endfunction

    task body();
      for (int a = 0; a < DEPTH; a++)
        for (int step = 0; step < 2; step++) begin
          req = sram_item::type_id::create("req");
          start_item(req);
          if (!req.randomize() with { en == 1; we == (step == 0); addr == a; })
            `uvm_fatal("SEQ", "randomize failed")
          finish_item(req);
        end
    endtask
  endclass

  // Drives on the falling edge. The DUT samples on the rising edge, so the
  // inputs are stable for half a clock before that and there is no race.
  class sram_driver extends uvm_driver #(sram_item);
    `uvm_component_utils(sram_driver)
    virtual sram_if vif;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      if (!uvm_config_db#(virtual sram_if)::get(this, "", "vif", vif))
        `uvm_fatal("DRV", "no virtual interface")
    endfunction

    task run_phase(uvm_phase phase);
      forever begin
        @(negedge vif.clk);
        // try_next_item does not block, so with no item we can go idle.
        // get_next_item would wait here and leave the last request active.
        seq_item_port.try_next_item(req);
        if (req == null) begin
          vif.en <= 0;
        end else begin
          vif.en    <= req.en;
          vif.we    <= req.we;
          vif.be    <= req.be;
          vif.addr  <= req.addr;
          vif.wdata <= req.wdata;
          seq_item_port.item_done();
        end
      end
    endtask
  endclass

  // Watches the pins only. It never talks to the driver, so a driver bug
  // cannot hide itself.
  class sram_monitor extends uvm_monitor;
    `uvm_component_utils(sram_monitor)
    virtual sram_if vif;
    uvm_analysis_port #(sram_item) ap;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
      if (!uvm_config_db#(virtual sram_if)::get(this, "", "vif", vif))
        `uvm_fatal("MON", "no virtual interface")
    endfunction

    task run_phase(uvm_phase phase);
      sram_item t;
      forever begin
        @(posedge vif.clk);
        if (vif.en) begin
          t = sram_item::type_id::create("t");
          t.en    = 1;
          t.we    = vif.we;
          t.be    = vif.be;
          t.addr  = vif.addr;
          t.wdata = vif.wdata;
          // The DUT updates rdata at this same rising edge. Reading it now
          // would give the old value, so wait for the falling edge.
          @(negedge vif.clk);
          t.rdata = vif.rdata;
          ap.write(t);
        end
      end
    endtask
  endclass

  class sram_agent extends uvm_agent;
    `uvm_component_utils(sram_agent)
    uvm_sequencer #(sram_item) sqr;
    sram_driver  drv;
    sram_monitor mon;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      sqr = uvm_sequencer#(sram_item)::type_id::create("sqr", this);
      drv = sram_driver::type_id::create("drv", this);
      mon = sram_monitor::type_id::create("mon", this);
    endfunction

    function void connect_phase(uvm_phase phase);
      drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
  endclass

  // Keeps its own copy of the memory and compares every read with it.
  class sram_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(sram_scoreboard)
    uvm_analysis_imp #(sram_item, sram_scoreboard) imp;

    bit [DATA_W-1:0] ref_mem [DEPTH];
    bit [BE_W-1:0]   written [DEPTH];   // which bytes have a known value

    int writes, reads, bytes_checked, bytes_unknown;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      imp = new("imp", this);
    endfunction

    // Called by the monitor's analysis port for each transaction.
    function void write(sram_item t);
      if (t.we) writes++; else reads++;

      for (int i = 0; i < BE_W; i++) begin
        if (t.we) begin
          if (t.be[i]) begin
            ref_mem[t.addr][8*i +: 8] = t.wdata[8*i +: 8];
            written[t.addr][i] = 1;
          end
        end else if (!written[t.addr][i]) begin
          // Never written, so there is no correct answer to compare with.
          bytes_unknown++;
        end else begin
          bytes_checked++;
          // !== also fails on X, where != would give X and count as false.
          if (t.rdata[8*i +: 8] !== ref_mem[t.addr][8*i +: 8])
            `uvm_error("SCB", $sformatf("byte %0d: expected %h, got %s",
                       i, ref_mem[t.addr][8*i +: 8], t.convert2string()))
        end
      end
    endfunction

    // A test that compared nothing must not count as a pass.
    function void check_phase(uvm_phase phase);
      if (bytes_checked == 0) `uvm_error("SCB", "no read data was checked")
    endfunction

    function void report_phase(uvm_phase phase);
      `uvm_info("SCB", $sformatf(
        "writes=%0d reads=%0d bytes_checked=%0d bytes_never_written=%0d",
        writes, reads, bytes_checked, bytes_unknown), UVM_LOW)
    endfunction
  endclass

  // uvm_subscriber already has an analysis_export; we only add write().
  class sram_coverage extends uvm_subscriber #(sram_item);
    `uvm_component_utils(sram_coverage)
    sram_item t;

    covergroup cg;
      cp_we: coverpoint t.we { bins read = {0}; bins write = {1}; }

      // One bin per byte-enable value. be has no meaning on a read.
      cp_be: coverpoint t.be iff (t.we) { bins value[] = {[0:2**BE_W-1]}; }

      // The first and last address get their own bins: edges break most often.
      cp_addr: coverpoint t.addr {
        bins first = {0};
        bins low   = {[1:DEPTH/2-1]};
        bins high  = {[DEPTH/2:DEPTH-2]};
        bins last  = {DEPTH-1};
      }

      we_x_addr: cross cp_we, cp_addr;
    endgroup

    function new(string name, uvm_component parent);
      super.new(name, parent);
      cg = new();
    endfunction

    function void write(sram_item t);
      this.t = t;
      cg.sample();
    endfunction

    function void report_phase(uvm_phase phase);
      `uvm_info("COV", $sformatf("we=%0.1f%% be=%0.1f%% addr=%0.1f%% we_x_addr=%0.1f%%",
        cg.cp_we.get_inst_coverage(), cg.cp_be.get_inst_coverage(),
        cg.cp_addr.get_inst_coverage(), cg.we_x_addr.get_inst_coverage()), UVM_LOW)
    endfunction
  endclass

  class sram_env extends uvm_env;
    `uvm_component_utils(sram_env)
    sram_agent      agent;
    sram_scoreboard scb;
    sram_coverage   cov;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      agent = sram_agent::type_id::create("agent", this);
      scb   = sram_scoreboard::type_id::create("scb", this);
      cov   = sram_coverage::type_id::create("cov", this);
    endfunction

    function void connect_phase(uvm_phase phase);
      agent.mon.ap.connect(scb.imp);
      agent.mon.ap.connect(cov.analysis_export);
    endfunction
  endclass

  class sram_test extends uvm_test;
    `uvm_component_utils(sram_test)
    sram_env env;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      env = sram_env::type_id::create("env", this);
    endfunction

    task run_phase(uvm_phase phase);
      random_seq     rnd   = random_seq::type_id::create("rnd");
      sweep_seq      sweep = sweep_seq::type_id::create("sweep");
      write_read_seq wr_rd = write_read_seq::type_id::create("wr_rd");

      phase.raise_objection(this);
      rnd.start(env.agent.sqr);     // first, while the memory is still unknown
      sweep.start(env.agent.sqr);
      wr_rd.start(env.agent.sqr);
      // The driver finishes an item before the monitor has seen its result.
      // Two more clocks let the last read reach the scoreboard.
      #20;
      phase.drop_objection(this);
    endtask
  endclass
endpackage
