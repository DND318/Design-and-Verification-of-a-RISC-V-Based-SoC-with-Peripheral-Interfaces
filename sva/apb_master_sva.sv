`timescale 1ns/1ps
// APB4 protocol checker for the master side of axi_lite_to_apb (ARM IHI 0024): shared bus, one PSEL per slot.
module apb_master_sva #(
  parameter logic [15:0] SLOT_EN  = 16'h003F,
  parameter int          MAX_WAIT = 64
) (
  input logic         clk_i,
  input logic         rst_ni,
  input logic [15:0]  psel_o,
  input logic         penable_o,
  input logic         pwrite_o,
  input logic [11:0]  paddr_o,
  input logic [31:0]  pwdata_o,
  input logic [3:0]   pstrb_o,
  input logic [2:0]   pprot_o,
  input logic [15:0]  pready_i,
  input logic [15:0]  pslverr_i
);

  wire sel = |psel_o;
  wire rdy = |(psel_o & pready_i);

  int unsigned wait_cnt;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) wait_cnt <= 0;
    else         wait_cnt <= (sel && penable_o && !rdy) ? wait_cnt + 1 : 0;
  end

  // 4.1 Reset: no slave selected
  m_idle_in_reset: assert property (@(posedge clk_i) !rst_ni |-> (psel_o == 16'd0 && penable_o !== 1'b1))
    else $error("SVA: [APB 4.1] PSEL/PENABLE High during reset (%m)");

  // 2 At most one PSELx at a time
  m_psel_onehot: assert property (@(posedge clk_i) disable iff (!rst_ni)
    !$isunknown(psel_o) && $onehot0(psel_o))
    else $error("SVA: [APB 2] more than one PSELx High (%m)");

  // Bridge: only enabled slots are ever selected
  m_psel_enabled: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (psel_o & ~SLOT_EN) == 16'd0)
    else $error("SVA: [BRIDGE] PSEL of a disabled slot (%m)");

  // 4.1 SETUP is followed by ACCESS of the same slave
  m_setup_then_access: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (sel && !penable_o) |=> (penable_o && $stable(psel_o)))
    else $error("SVA: [APB 4.1] SETUP not followed by ACCESS of the same slave (%m)");

  // 4.1 A transfer starts in SETUP
  m_first_cycle_setup: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (sel && !$past(sel)) |-> !penable_o)
    else $error("SVA: [APB 4.1] PENABLE High in the first PSEL cycle (%m)");

  // 4.1 PENABLE only with PSEL
  m_penable_with_psel: assert property (@(posedge clk_i) disable iff (!rst_ni)
    penable_o |-> sel)
    else $error("SVA: [APB 4.1] PENABLE High without PSEL (%m)");

  // 3.1.2 Wait states: stay in ACCESS of the same slave until PREADY
  m_hold_until_ready: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (sel && penable_o && !rdy) |=> (penable_o && $stable(psel_o)))
    else $error("SVA: [APB 3.1.2] ACCESS left before PREADY (%m)");

  // 4.1 PENABLE goes Low after the transfer completes
  m_penable_low_after: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (sel && penable_o && rdy) |=> !penable_o)
    else $error("SVA: [APB 4.1] PENABLE still High after the transfer (%m)");

  // 3.1 Address, direction, data, strobes and protection stable in ACCESS
  m_stable_in_access: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (sel && penable_o) |-> ($stable(paddr_o) && $stable(pwrite_o) && $stable(pwdata_o) &&
                            $stable(pstrb_o) && $stable(pprot_o)))
    else $error("SVA: [APB 3.1] PADDR/PWRITE/PWDATA/PSTRB/PPROT changed in ACCESS (%m)");

  // 3.2 No write strobes on a read
  m_read_no_strb: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (sel && !pwrite_o) |-> (pstrb_o == 4'b0000))
    else $error("SVA: [APB 3.2] PSTRB not zero on a read (%m)");

  // Control known while a slave is selected
  m_ctrl_known: assert property (@(posedge clk_i) disable iff (!rst_ni)
    sel |-> !$isunknown({penable_o, pwrite_o, paddr_o, pstrb_o, pprot_o}))
    else $error("SVA: [APB 2] control signals unknown while PSEL is High (%m)");

  // Recommended: bounded number of wait states
  m_max_wait: assert property (@(posedge clk_i) disable iff (!rst_ni)
    wait_cnt < MAX_WAIT)
    else $error("SVA: [APB REC] PREADY Low for %0d cycles (%m)", MAX_WAIT);

  wire unused_err = |pslverr_i;

endmodule
