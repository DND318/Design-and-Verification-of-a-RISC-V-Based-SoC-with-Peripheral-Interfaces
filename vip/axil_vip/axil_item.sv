// AXI4-Lite transfer
class axil_item extends uvm_sequence_item;
  rand bit          write;
  rand bit [31:0]   addr;
  rand bit [31:0]   data;
  rand bit [3:0]    strb;
  rand bit [2:0]    prot;
  rand int unsigned aw_delay;
  rand int unsigned w_delay;
  rand int unsigned resp_delay;
  rand bit          ready_early;
  bit               in_order;

  bit [1:0]         resp;
  bit [31:0]        rdata;
  int unsigned      addr_wait;
  int unsigned      resp_wait;
  int               skew;
  bit               collide;
  bit               prio_viol;

  constraint c_addr  { addr[31:16] == 16'h1000; addr[1:0] == 2'b00;
                       addr[11:6] dist {0 := 9, [1:63] :/ 1}; }
  constraint c_strb  { !write -> strb == 4'h0;
                       write -> strb dist {4'hF := 6, [0:14] :/ 4}; }
  constraint c_dly   { aw_delay <= 8; w_delay <= 8; resp_delay <= 8; }

  `uvm_object_utils_begin(axil_item)
    `uvm_field_int(write, UVM_DEFAULT)
    `uvm_field_int(addr, UVM_DEFAULT | UVM_HEX)
    `uvm_field_int(data, UVM_DEFAULT | UVM_HEX)
    `uvm_field_int(strb, UVM_DEFAULT | UVM_HEX)
    `uvm_field_int(prot, UVM_DEFAULT)
    `uvm_field_int(resp, UVM_DEFAULT)
    `uvm_field_int(rdata, UVM_DEFAULT | UVM_HEX)
  `uvm_object_utils_end

  function new(string name = "axil_item");
    super.new(name);
  endfunction

  function string brief();
    return $sformatf("%s %08h data=%08h strb=%h prot=%0d resp=%0d",
                     write ? "WR" : "RD", addr, write ? data : rdata, strb, prot, resp);
  endfunction
endclass
