// AXI4-Lite master VIP package
package axil_vip_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  localparam bit [1:0] RESP_OKAY   = 2'b00;
  localparam bit [1:0] RESP_SLVERR = 2'b10;

  `include "axil_item.sv"
  `include "axil_driver.sv"
  `include "axil_monitor.sv"
  `include "axil_agent.sv"
endpackage
