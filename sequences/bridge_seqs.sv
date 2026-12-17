// bridge sequences: smoke, rand
class bridge_base_seq extends uvm_sequence #(axil_item);
  `uvm_object_utils(bridge_base_seq)
  int unsigned n_items   = 200;
  int unsigned max_dly   = 0;
  int unsigned early_pct = 100;
  int unsigned off_pct   = 0;

  function new(string name = "bridge_base_seq");
    super.new(name);
  endfunction

  task send(bit wr, bit [31:0] a, bit [31:0] d = 32'h0, bit [3:0] s = 4'hF);
    axil_item it = axil_item::type_id::create("it");
    it.in_order = 1;
    start_item(it);
    if (!it.randomize() with { write == wr; addr == a; data == d; strb == (wr ? s : 4'h0);
                               aw_delay == 0; w_delay == 0; resp_delay == 0; ready_early == 1; })
      `uvm_fatal("SEQ", "randomize failed")
    finish_item(it);
  endtask

  task send_rand();
    axil_item it = axil_item::type_id::create("it");
    start_item(it);
    if (!it.randomize() with { addr[15:12] dist {[0:5] :/ (100 - off_pct), [6:15] :/ off_pct};
                               aw_delay <= max_dly; w_delay <= max_dly; resp_delay <= max_dly;
                               ready_early dist {1 := early_pct, 0 := 100 - early_pct}; })
      `uvm_fatal("SEQ", "randomize failed")
    finish_item(it);
  endtask

  task body();
    repeat (n_items) send_rand();
  endtask
endclass

class bridge_smoke_seq extends bridge_base_seq;
  `uvm_object_utils(bridge_smoke_seq)
  function new(string name = "bridge_smoke_seq");
    super.new(name);
  endfunction
  task body();
    for (int s = 0; s < 6; s++) begin
      send(1, 32'h1000_0000 | (s << 12) | 32'h010, 32'hA500_0000 | s);
      send(1, 32'h1000_0000 | (s << 12) | 32'hFFC, 32'h5A00_0000 | s, 4'h5);
      send(0, 32'h1000_0000 | (s << 12) | 32'h010);
      send(0, 32'h1000_0000 | (s << 12) | 32'hFFC);
    end
    send(1, 32'h1000_7000, 32'hDEAD_BEEF);
    send(0, 32'h1000_7000);
  endtask
endclass

class bridge_rand_seq extends bridge_base_seq;
  `uvm_object_utils(bridge_rand_seq)
  function new(string name = "bridge_rand_seq");
    super.new(name);
  endfunction
endclass
