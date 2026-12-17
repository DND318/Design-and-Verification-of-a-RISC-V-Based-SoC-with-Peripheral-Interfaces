// APB transfer
class apbs_item extends uvm_sequence_item;
  int unsigned slot;
  bit          write;
  bit [11:0]   addr;
  bit [31:0]   wdata;
  bit [3:0]    strb;
  bit [2:0]    prot;
  bit [31:0]   rdata;
  bit          slverr;
  int unsigned waits;

  `uvm_object_utils_begin(apbs_item)
    `uvm_field_int(slot, UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(write, UVM_DEFAULT)
    `uvm_field_int(addr, UVM_DEFAULT | UVM_HEX)
    `uvm_field_int(wdata, UVM_DEFAULT | UVM_HEX)
    `uvm_field_int(strb, UVM_DEFAULT | UVM_HEX)
    `uvm_field_int(prot, UVM_DEFAULT)
    `uvm_field_int(rdata, UVM_DEFAULT | UVM_HEX)
    `uvm_field_int(slverr, UVM_DEFAULT)
    `uvm_field_int(waits, UVM_DEFAULT | UVM_DEC)
  `uvm_object_utils_end

  function new(string name = "apbs_item");
    super.new(name);
  endfunction
endclass
