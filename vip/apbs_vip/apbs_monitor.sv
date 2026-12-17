// APB monitor
class apbs_monitor extends uvm_monitor;
  `uvm_component_utils(apbs_monitor)
  virtual apbs_if vif;
  uvm_analysis_port #(apbs_item) ap;
  int unsigned n_xfer;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual apbs_if)::get(this, "", "apb_vif", vif))
      `uvm_fatal("NOVIF", "virtual apbs_if not set")
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned waits;
    int unsigned slot;
    apbs_item    t;
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n !== 1'b1) begin waits = 0; continue; end
      if (!$onehot0(vif.mon_cb.psel))
        `uvm_error("APB_MON", $sformatf("PSEL not one-hot: %04h", vif.mon_cb.psel))
      if (vif.mon_cb.psel == 0 || !vif.mon_cb.penable) begin waits = 0; continue; end
      slot = 0;
      for (int i = 15; i >= 0; i--) if (vif.mon_cb.psel[i]) slot = i;
      if (!vif.mon_cb.pready[slot]) begin waits++; continue; end
      t = apbs_item::type_id::create("t");
      t.slot   = slot;
      t.write  = vif.mon_cb.pwrite;
      t.addr   = vif.mon_cb.paddr;
      t.wdata  = vif.mon_cb.pwdata;
      t.strb   = vif.mon_cb.pstrb;
      t.prot   = vif.mon_cb.pprot;
      t.rdata  = vif.mon_cb.prdata[32*slot +: 32];
      t.slverr = vif.mon_cb.pslverr[slot];
      t.waits  = waits;
      waits    = 0;
      n_xfer++;
      ap.write(t);
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("APB_MON", $sformatf("transfers %0d", n_xfer), UVM_LOW)
  endfunction
endclass
