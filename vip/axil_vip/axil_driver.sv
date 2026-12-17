// AXI4-Lite master driver
class axil_driver extends uvm_driver #(axil_item);
  `uvm_component_utils(axil_driver)
  virtual axil_if      vif;
  int unsigned         timeout = 500;
  int unsigned         outstanding;
  mailbox #(axil_item) wr_mb;
  mailbox #(axil_item) rd_mb;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    wr_mb = new(1);
    rd_mb = new(1);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual axil_if)::get(this, "", "axi_vif", vif))
      `uvm_fatal("NOVIF", "virtual axil_if not set")
    void'(uvm_config_db#(int unsigned)::get(this, "", "timeout", timeout));
  endfunction

  task run_phase(uvm_phase phase);
    vif.awvalid <= 1'b0; vif.wvalid <= 1'b0; vif.bready <= 1'b0;
    vif.arvalid <= 1'b0; vif.rready <= 1'b0;
    vif.awaddr  <= '0;   vif.awprot <= '0;   vif.wdata  <= '0; vif.wstrb <= '0;
    vif.araddr  <= '0;   vif.arprot <= '0;
    wait (vif.rst_n === 1'b1);
    @(vif.drv_cb);
    fork
      get_loop();
      wr_loop();
      rd_loop();
    join
  endtask

  task wait_idle();
    while (outstanding != 0) @(vif.drv_cb);
  endtask

  task get_loop();
    axil_item it;
    forever begin
      seq_item_port.get_next_item(it);
      if (it.in_order) wait_idle();
      outstanding++;
      if (it.write) wr_mb.put(it);
      else          rd_mb.put(it);
      seq_item_port.item_done();
    end
  endtask

  task wr_loop();
    axil_item it;
    forever begin
      wr_mb.get(it);
      fork
        begin repeat (it.aw_delay) @(vif.drv_cb); drive_aw(it); end
        begin repeat (it.w_delay)  @(vif.drv_cb); drive_w(it);  end
      join
      wait_b(it);
      outstanding--;
    end
  endtask

  task rd_loop();
    axil_item it;
    forever begin
      rd_mb.get(it);
      repeat (it.aw_delay) @(vif.drv_cb);
      drive_ar(it);
      wait_r(it);
      outstanding--;
    end
  endtask

  task drive_aw(axil_item it);
    int unsigned n = 0;
    vif.drv_cb.awaddr  <= it.addr;
    vif.drv_cb.awprot  <= it.prot;
    vif.drv_cb.awvalid <= 1'b1;
    do begin @(vif.drv_cb); n++; end while (!vif.drv_cb.awready && n <= timeout);
    if (n > timeout) `uvm_error("AXI_DRV", $sformatf("no AWREADY for %s", it.brief()))
    vif.drv_cb.awvalid <= 1'b0;
    vif.drv_cb.awaddr  <= $urandom;
    vif.drv_cb.awprot  <= $urandom;
  endtask

  task drive_w(axil_item it);
    int unsigned n = 0;
    vif.drv_cb.wdata  <= it.data;
    vif.drv_cb.wstrb  <= it.strb;
    vif.drv_cb.wvalid <= 1'b1;
    do begin @(vif.drv_cb); n++; end while (!vif.drv_cb.wready && n <= timeout);
    if (n > timeout) `uvm_error("AXI_DRV", $sformatf("no WREADY for %s", it.brief()))
    vif.drv_cb.wvalid <= 1'b0;
    vif.drv_cb.wdata  <= $urandom;
    vif.drv_cb.wstrb  <= $urandom;
  endtask

  task drive_ar(axil_item it);
    int unsigned n = 0;
    vif.drv_cb.araddr  <= it.addr;
    vif.drv_cb.arprot  <= it.prot;
    vif.drv_cb.arvalid <= 1'b1;
    do begin @(vif.drv_cb); n++; end while (!vif.drv_cb.arready && n <= timeout);
    if (n > timeout) `uvm_error("AXI_DRV", $sformatf("no ARREADY for %s", it.brief()))
    vif.drv_cb.arvalid <= 1'b0;
    vif.drv_cb.araddr  <= $urandom;
    vif.drv_cb.arprot  <= $urandom;
  endtask

  task wait_b(axil_item it);
    int unsigned n = 0;
    if (!it.ready_early) begin
      while (!vif.drv_cb.bvalid && n <= timeout) begin @(vif.drv_cb); n++; end
      repeat (it.resp_delay) @(vif.drv_cb);
    end
    vif.drv_cb.bready <= 1'b1;
    do begin @(vif.drv_cb); n++; end while (!vif.drv_cb.bvalid && n <= timeout);
    if (n > timeout) `uvm_error("AXI_DRV", $sformatf("no B response for %s", it.brief()))
    vif.drv_cb.bready <= 1'b0;
  endtask

  task wait_r(axil_item it);
    int unsigned n = 0;
    if (!it.ready_early) begin
      while (!vif.drv_cb.rvalid && n <= timeout) begin @(vif.drv_cb); n++; end
      repeat (it.resp_delay) @(vif.drv_cb);
    end
    vif.drv_cb.rready <= 1'b1;
    do begin @(vif.drv_cb); n++; end while (!vif.drv_cb.rvalid && n <= timeout);
    if (n > timeout) `uvm_error("AXI_DRV", $sformatf("no R response for %s", it.brief()))
    vif.drv_cb.rready <= 1'b0;
  endtask
endclass
