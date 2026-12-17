// AXI4-Lite monitor
class axil_monitor extends uvm_monitor;
  `uvm_component_utils(axil_monitor)
  virtual axil_if vif;
  uvm_analysis_port #(axil_item) ap;
  int unsigned n_wr, n_rd;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual axil_if)::get(this, "", "axi_vif", vif))
      `uvm_fatal("NOVIF", "virtual axil_if not set")
  endfunction

  task run_phase(uvm_phase phase);
    axil_item    aw_q[$], ar_q[$];
    bit [31:0]   wd_q[$];
    bit [3:0]    ws_q[$];
    int unsigned aw_t_q[$], w_t_q[$];
    int unsigned cyc, aw_t0, w_t0, ar_t0, b_t0, r_t0;
    bit          aw_on, w_on, ar_on, b_on, r_on;
    bit          b_hold, r_hold;
    bit [1:0]    b_resp_q, r_resp_q;
    bit [31:0]   r_data_q;
    axil_item    t;
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n !== 1'b1) begin
        aw_q.delete(); ar_q.delete(); wd_q.delete(); ws_q.delete(); aw_t_q.delete(); w_t_q.delete();
        {aw_on, w_on, ar_on, b_on, r_on, b_hold, r_hold} = '0;
        continue;
      end
      cyc++;

      if (b_hold && !(vif.mon_cb.bvalid && vif.mon_cb.bresp == b_resp_q))
        `uvm_error("AXI_MON", "BVALID dropped or BRESP changed before BREADY")
      if (r_hold && !(vif.mon_cb.rvalid && vif.mon_cb.rresp == r_resp_q && vif.mon_cb.rdata == r_data_q))
        `uvm_error("AXI_MON", "RVALID dropped or RDATA/RRESP changed before RREADY")
      b_hold   = vif.mon_cb.bvalid && !vif.mon_cb.bready;
      r_hold   = vif.mon_cb.rvalid && !vif.mon_cb.rready;
      b_resp_q = vif.mon_cb.bresp;
      r_resp_q = vif.mon_cb.rresp;
      r_data_q = vif.mon_cb.rdata;

      if (vif.mon_cb.awvalid && !aw_on) begin aw_on = 1; aw_t0 = cyc; end
      if (vif.mon_cb.wvalid  && !w_on)  begin w_on  = 1; w_t0  = cyc; end
      if (vif.mon_cb.arvalid && !ar_on) begin ar_on = 1; ar_t0 = cyc; end
      if (vif.mon_cb.bvalid  && !b_on)  begin b_on  = 1; b_t0  = cyc; end
      if (vif.mon_cb.rvalid  && !r_on)  begin r_on  = 1; r_t0  = cyc; end

      if (vif.mon_cb.awvalid && vif.mon_cb.awready) begin
        t = axil_item::type_id::create("t");
        t.write     = 1;
        t.addr      = vif.mon_cb.awaddr;
        t.prot      = vif.mon_cb.awprot;
        t.addr_wait = cyc - aw_t0;
        t.collide   = vif.mon_cb.arvalid;
        aw_q.push_back(t);
        aw_t_q.push_back(aw_t0);
        aw_on = 0;
      end
      if (vif.mon_cb.wvalid && vif.mon_cb.wready) begin
        wd_q.push_back(vif.mon_cb.wdata);
        ws_q.push_back(vif.mon_cb.wstrb);
        w_t_q.push_back(w_t0);
        w_on = 0;
      end
      if (vif.mon_cb.arvalid && vif.mon_cb.arready) begin
        t = axil_item::type_id::create("t");
        t.write     = 0;
        t.addr      = vif.mon_cb.araddr;
        t.prot      = vif.mon_cb.arprot;
        t.addr_wait = cyc - ar_t0;
        t.collide   = (cyc != ar_t0);
        t.prio_viol = vif.mon_cb.awvalid && vif.mon_cb.wvalid;
        ar_q.push_back(t);
        ar_on = 0;
      end

      if (vif.mon_cb.bvalid && vif.mon_cb.bready) begin
        b_on = 0;
        if (aw_q.size() == 0 || wd_q.size() == 0)
          `uvm_error("AXI_MON", "B handshake without a finished AW and W")
        else begin
          t           = aw_q.pop_front();
          t.data      = wd_q.pop_front();
          t.strb      = ws_q.pop_front();
          t.skew      = int'(w_t_q.pop_front()) - int'(aw_t_q.pop_front());
          t.resp      = vif.mon_cb.bresp;
          t.resp_wait = cyc - b_t0;
          n_wr++;
          ap.write(t);
        end
      end
      if (vif.mon_cb.rvalid && vif.mon_cb.rready) begin
        r_on = 0;
        if (ar_q.size() == 0)
          `uvm_error("AXI_MON", "R handshake without an AR")
        else begin
          t           = ar_q.pop_front();
          t.rdata     = vif.mon_cb.rdata;
          t.resp      = vif.mon_cb.rresp;
          t.resp_wait = cyc - r_t0;
          n_rd++;
          ap.write(t);
        end
      end
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("AXI_MON", $sformatf("writes %0d, reads %0d", n_wr, n_rd), UVM_LOW)
  endfunction
endclass
