// bridge env package
package bridge_env_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import axil_vip_pkg::*;
  import apbs_vip_pkg::*;

  `uvm_analysis_imp_decl(_axi)
  `uvm_analysis_imp_decl(_apb)

  `include "bridge_scoreboard.sv"
  `include "bridge_coverage.sv"
  `include "bridge_env.sv"
endpackage
