# Timing constraints for the AXI4-Lite-to-APB bridge (50 MHz, same as DE2-115)
current_design axi_lite_to_apb

create_clock -name clk -period 20.0 [get_ports clk_i]
set_clock_uncertainty 0.25 [get_clocks clk]
set_clock_transition  0.15 [get_clocks clk]
set_propagated_clock [get_clocks clk]

# Every input/output except the clock: 20% of the period for logic outside the block
set clk_indx [lsearch [all_inputs] [get_ports clk_i]]
set in_wo_clk [lreplace [all_inputs] $clk_indx $clk_indx]

set_input_delay  4.0 -clock clk $in_wo_clk
set_output_delay 4.0 -clock clk [all_outputs]

set_driving_cell -lib_cell sky130_fd_sc_hd__inv_2 -pin Y $in_wo_clk
set_load 0.0334 [all_outputs]

set_max_fanout 10 [current_design]
set_max_transition 1.5 [current_design]
