// APB slave model (16 slots)
class apbs_responder extends uvm_component;
  `uvm_component_utils(apbs_responder)
  virtual apbs_if vif;
  apbs_cfg        cfg;
  bit [31:0]      mem[int];

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual apbs_if)::get(this, "", "apb_vif", vif))
      `uvm_fatal("NOVIF", "virtual apbs_if not set")
    if (!uvm_config_db#(apbs_cfg)::get(this, "", "cfg", cfg))
      cfg = apbs_cfg::type_id::create("cfg");
  endfunction

  function bit [511:0] rnd512();
    bit [511:0] r;
    for (int i = 0; i < 16; i++) r[32*i +: 32] = $urandom;
    return r;
  endfunction

  task drive_idle();
    vif.drv_cb.pready  <= cfg.noise ? 16'($urandom) : 16'h0;
    vif.drv_cb.pslverr <= cfg.noise ? 16'($urandom) : 16'h0;
    vif.drv_cb.prdata  <= cfg.noise ? rnd512() : '0;
  endtask

  task run_phase(uvm_phase phase);
    vif.pready <= '0; vif.pslverr <= '0; vif.prdata <= '0;
    forever begin
      @(vif.drv_cb);
      if (vif.rst_n !== 1'b1) continue;
      if (vif.drv_cb.psel != 0) serve();
      else drive_idle();
    end
  endtask

  task serve();
    bit [15:0]    sel   = vif.drv_cb.psel;
    bit [11:0]    addr  = vif.drv_cb.paddr;
    bit           wr    = vif.drv_cb.pwrite;
    int unsigned  slot  = 0;
    int unsigned  w     = $urandom_range(cfg.max_wait, cfg.min_wait);
    bit           err   = ($urandom_range(99) < cfg.err_pct);
    int           key;
    bit [31:0]    rd;
    bit [15:0]    rdy, slv;
    bit [511:0]   pr;
    if (vif.drv_cb.penable)
      `uvm_error("APB_RSP", "PENABLE High in the first PSEL cycle (no SETUP phase)")
    for (int i = 15; i >= 0; i--) if (sel[i]) slot = i;
    key = slot * 4096 + (addr >> 2);
    if (!mem.exists(key)) mem[key] = $urandom;
    rd = mem[key];
    for (int i = 0; i <= w; i++) begin
      rdy = cfg.noise ? 16'($urandom) : 16'h0;
      slv = cfg.noise ? 16'($urandom) : 16'h0;
      pr  = cfg.noise ? rnd512() : '0;
      rdy[slot]          = (i == w);
      slv[slot]          = (i == w) && err;
      pr[32*slot +: 32]  = (i == w) ? rd : $urandom;
      vif.drv_cb.pready  <= rdy;
      vif.drv_cb.pslverr <= slv;
      vif.drv_cb.prdata  <= pr;
      @(vif.drv_cb);
      if (!(vif.drv_cb.penable && vif.drv_cb.psel == sel && vif.drv_cb.paddr == addr && vif.drv_cb.pwrite == wr))
        `uvm_error("APB_RSP", $sformatf("ACCESS cycle %0d of slot %0d: PSEL/PENABLE/PADDR/PWRITE not held", i, slot))
    end
    if (wr && !err)
      for (int b = 0; b < 4; b++)
        if (vif.drv_cb.pstrb[b]) mem[key][8*b +: 8] = vif.drv_cb.pwdata[8*b +: 8];
    drive_idle();
  endtask
endclass
