// bridge env
class bridge_env extends uvm_env;
  `uvm_component_utils(bridge_env)
  axil_agent        axi;
  apbs_agent        apb;
  bridge_scoreboard scb;
  bridge_coverage   cov;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    axi = axil_agent::type_id::create("axi", this);
    apb = apbs_agent::type_id::create("apb", this);
    scb = bridge_scoreboard::type_id::create("scb", this);
    cov = bridge_coverage::type_id::create("cov", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    axi.mon.ap.connect(scb.axi_imp);
    axi.mon.ap.connect(cov.axi_imp);
    apb.mon.ap.connect(scb.apb_imp);
    apb.mon.ap.connect(cov.apb_imp);
  endfunction
endclass
