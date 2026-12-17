// bridge functional coverage
class bridge_coverage extends uvm_component;
  `uvm_component_utils(bridge_coverage)
  uvm_analysis_imp_axi #(axil_item, bridge_coverage) axi_imp;
  uvm_analysis_imp_apb #(apbs_item, bridge_coverage) apb_imp;
  axil_item a;
  apbs_item p;

  covergroup cg_axi;
    cp_kind: coverpoint a.write { bins rd = {0}; bins wr = {1}; }
    cp_slot: coverpoint a.addr[15:12] { bins en[] = {[0:5]}; bins off = {[6:15]}; }
    cp_resp: coverpoint a.resp { bins okay = {0}; bins slverr = {2}; }
    cp_strb: coverpoint a.strb iff (a.write) {
      bins none  = {0};
      bins full  = {15};
      bins one[] = {1, 2, 4, 8};
      bins half[] = {3, 12};
      bins other = {5, 6, 7, 9, 10, 11, 13, 14};
    }
    cp_resp_wait: coverpoint a.resp_wait { bins w0 = {0}; bins w1 = {1}; bins w2_4 = {[2:4]}; bins w5p = {[5:20]}; }
    cp_addr_wait: coverpoint a.addr_wait { bins w0 = {0}; bins w1 = {1}; bins w2_4 = {[2:4]}; bins w5p = {[5:100]}; }
    cp_skew: coverpoint a.skew iff (a.write) { bins w_first = {[-20:-1]}; bins same = {0}; bins aw_first = {[1:20]}; }
    cp_collide: coverpoint a.collide { bins no = {0}; bins yes = {1}; }
    cx_kind_resp: cross cp_kind, cp_resp;
    cx_kind_slot: cross cp_kind, cp_slot;
    cx_kind_wait: cross cp_kind, cp_resp_wait;
    cx_kind_collide: cross cp_kind, cp_collide;
  endgroup

  covergroup cg_apb;
    cp_write: coverpoint p.write { bins rd = {0}; bins wr = {1}; }
    cp_wait: coverpoint p.waits { bins w0 = {0}; bins w1 = {1}; bins w2_4 = {[2:4]}; bins w5p = {[5:15]}; }
    cp_err: coverpoint p.slverr { bins ok = {0}; bins err = {1}; }
    cp_prot: coverpoint p.prot { bins v[] = {[0:7]}; }
    cx_write_wait_err: cross cp_write, cp_wait, cp_err;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    axi_imp = new("axi_imp", this);
    apb_imp = new("apb_imp", this);
    cg_axi  = new();
    cg_apb  = new();
  endfunction

  function void write_axi(axil_item t);
    a = t;
    cg_axi.sample();
  endfunction

  function void write_apb(apbs_item t);
    p = t;
    cg_apb.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COV", $sformatf("cg_axi %0.2f%%, cg_apb %0.2f%%", cg_axi.get_coverage(), cg_apb.get_coverage()), UVM_LOW)
  endfunction
endclass
