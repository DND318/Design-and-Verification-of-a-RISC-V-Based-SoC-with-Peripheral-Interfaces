// APB slave config
class apbs_cfg extends uvm_object;
  bit [15:0]   slot_en  = 16'h003F;
  int unsigned min_wait = 0;
  int unsigned max_wait = 0;
  int unsigned err_pct  = 0;
  bit          noise    = 1;

  `uvm_object_utils_begin(apbs_cfg)
    `uvm_field_int(slot_en, UVM_DEFAULT | UVM_HEX)
    `uvm_field_int(min_wait, UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(max_wait, UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(err_pct, UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(noise, UVM_DEFAULT)
  `uvm_object_utils_end

  function new(string name = "apbs_cfg");
    super.new(name);
  endfunction
endclass
