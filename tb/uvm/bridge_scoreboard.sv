// bridge scoreboard: AXI vs APB
class bridge_scoreboard extends uvm_component;
  `uvm_component_utils(bridge_scoreboard)
  uvm_analysis_imp_axi #(axil_item, bridge_scoreboard) axi_imp;
  uvm_analysis_imp_apb #(apbs_item, bridge_scoreboard) apb_imp;
  apbs_cfg     cfg;
  apbs_item    apb_q[$];
  bit [31:0]   shadow[int];
  int unsigned n_axi, n_apb, n_e2e, n_checked, n_errors;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    axi_imp = new("axi_imp", this);
    apb_imp = new("apb_imp", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(apbs_cfg)::get(this, "", "cfg", cfg))
      cfg = apbs_cfg::type_id::create("cfg");
  endfunction

  function void chk(bit ok, string what, axil_item t);
    n_checked++;
    if (!ok) begin
      n_errors++;
      `uvm_error("SCB", $sformatf("%s | %s", what, t.brief()))
    end
  endfunction

  function void write_apb(apbs_item p);
    n_apb++;
    apb_q.push_back(p);
  endfunction

  function void write_axi(axil_item t);
    int unsigned slot = t.addr[15:12];
    int          key  = slot * 4096 + (t.addr[11:0] >> 2);
    apbs_item    p;
    n_axi++;
    if (!t.write) chk(!t.prio_viol, "read accepted while AWVALID and WVALID were High (write has priority)", t);
    if (!cfg.slot_en[slot]) begin
      chk(apb_q.size() == 0, "APB transfer for a disabled slot", t);
      apb_q.delete();
      chk(t.resp == RESP_SLVERR, "disabled slot must answer SLVERR", t);
      return;
    end
    if (apb_q.size() == 0) begin
      chk(0, "AXI response without an APB transfer", t);
      return;
    end
    p = apb_q.pop_front();
    chk(p.slot == slot, $sformatf("APB slot %0d", p.slot), t);
    chk(p.addr == t.addr[11:0], $sformatf("PADDR %03h", p.addr), t);
    chk(p.write == t.write, $sformatf("PWRITE %0b", p.write), t);
    chk(p.prot == t.prot, $sformatf("PPROT %0d", p.prot), t);
    chk(t.resp == (p.slverr ? RESP_SLVERR : RESP_OKAY), $sformatf("resp for PSLVERR=%0b", p.slverr), t);
    if (t.write) begin
      chk(p.wdata == t.data, $sformatf("PWDATA %08h", p.wdata), t);
      chk(p.strb == t.strb, $sformatf("PSTRB %h", p.strb), t);
      if (!p.slverr)
        for (int b = 0; b < 4; b++)
          if (t.strb[b]) begin
            if (!shadow.exists(key)) shadow[key] = p.rdata;
            shadow[key][8*b +: 8] = t.data[8*b +: 8];
          end
    end else begin
      chk(p.strb == 4'h0, $sformatf("PSTRB %h on a read", p.strb), t);
      if (!p.slverr) begin
        chk(t.rdata == p.rdata, $sformatf("RDATA vs PRDATA %08h", p.rdata), t);
        if (shadow.exists(key)) begin
          n_e2e++;
          chk(t.rdata == shadow[key], $sformatf("end to end: last written %08h", shadow[key]), t);
        end
      end
    end
  endfunction

  function void check_phase(uvm_phase phase);
    if (apb_q.size() != 0)
      `uvm_error("SCB", $sformatf("%0d APB transfers without an AXI response", apb_q.size()))
    if (n_axi == 0)
      `uvm_error("SCB", "no AXI transfer finished")
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SCB", $sformatf("AXI %0d, APB %0d, end-to-end reads %0d, checks %0d, errors %0d",
                               n_axi, n_apb, n_e2e, n_checked, n_errors), UVM_LOW)
  endfunction
endclass
