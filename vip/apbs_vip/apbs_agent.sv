// APB slave agent
class apbs_agent extends uvm_agent;
  `uvm_component_utils(apbs_agent)
  apbs_responder rsp;
  apbs_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    rsp = apbs_responder::type_id::create("rsp", this);
    mon = apbs_monitor::type_id::create("mon", this);
  endfunction
endclass
