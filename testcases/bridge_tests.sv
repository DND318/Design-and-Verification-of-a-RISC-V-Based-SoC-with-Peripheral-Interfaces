// bridge tests: smoke, rand, stress, err
class bridge_base_test extends uvm_test;
  `uvm_component_utils(bridge_base_test)
  bridge_env env;
  apbs_cfg   cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg = apbs_cfg::type_id::create("cfg");
    set_cfg();
    uvm_config_db#(apbs_cfg)::set(this, "env.*", "cfg", cfg);
    env = bridge_env::type_id::create("env", this);
    uvm_top.set_timeout(5ms, 0);
  endfunction

  virtual function void set_cfg();
  endfunction

  virtual function bridge_base_seq make_seq();
    return null;
  endfunction

  task run_phase(uvm_phase phase);
    bridge_base_seq seq = make_seq();
    phase.raise_objection(this);
    if (seq == null) `uvm_fatal("TEST", "no sequence")
    `uvm_info("TEST", $sformatf("APB cfg: wait %0d..%0d, err %0d%%; seq: %0d items, delay <= %0d, early READY %0d%%, disabled slots %0d%%",
              cfg.min_wait, cfg.max_wait, cfg.err_pct, seq.n_items, seq.max_dly, seq.early_pct, seq.off_pct), UVM_LOW)
    seq.start(env.axi.sqr);
    env.axi.drv.wait_idle();
    #100;
    phase.drop_objection(this);
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server rs = uvm_report_server::get_server();
    if (rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL) == 0)
      `uvm_info("TEST", "TEST PASSED", UVM_NONE)
    else
      `uvm_info("TEST", "TEST FAILED", UVM_NONE)
  endfunction
endclass

class bridge_smoke_test extends bridge_base_test;
  `uvm_component_utils(bridge_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function bridge_base_seq make_seq();
    bridge_smoke_seq s = bridge_smoke_seq::type_id::create("s");
    return s;
  endfunction
endclass

class bridge_rand_test extends bridge_base_test;
  `uvm_component_utils(bridge_rand_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_cfg();
    cfg.max_wait = 4;
    cfg.err_pct  = 10;
  endfunction
  function bridge_base_seq make_seq();
    bridge_rand_seq s = bridge_rand_seq::type_id::create("s");
    s.n_items   = 500;
    s.max_dly   = 3;
    s.early_pct = 50;
    s.off_pct   = 10;
    return s;
  endfunction
endclass

class bridge_stress_test extends bridge_base_test;
  `uvm_component_utils(bridge_stress_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_cfg();
    cfg.max_wait = 15;
    cfg.err_pct  = 20;
  endfunction
  function bridge_base_seq make_seq();
    bridge_rand_seq s = bridge_rand_seq::type_id::create("s");
    s.n_items   = 300;
    s.max_dly   = 8;
    s.early_pct = 20;
    s.off_pct   = 10;
    return s;
  endfunction
endclass

class bridge_err_test extends bridge_base_test;
  `uvm_component_utils(bridge_err_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_cfg();
    cfg.max_wait = 2;
    cfg.err_pct  = 50;
  endfunction
  function bridge_base_seq make_seq();
    bridge_rand_seq s = bridge_rand_seq::type_id::create("s");
    s.n_items   = 200;
    s.max_dly   = 2;
    s.early_pct = 50;
    s.off_pct   = 40;
    return s;
  endfunction
endclass
