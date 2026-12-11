`timescale 1ns/1ps
// APB4 protocol checker for one APB slave port (AMBA APB spec ARM IHI 0024). Bound in sva/<blk>_bind.sv.
module apb_slave_sva #(
  parameter int MAX_WAIT = 64
) (
  input logic        clk_i,
  input logic        rst_ni,
  input logic        psel_i,
  input logic        penable_i,
  input logic        pwrite_i,
  input logic [11:0] paddr_i,
  input logic [31:0] pwdata_i,
  input logic [3:0]  pstrb_i,
  input logic [31:0] prdata_o,
  input logic        pready_o,
  input logic        pslverr_o
);

  int unsigned wait_cnt;
  int unsigned n_wr = 0, n_rd = 0, n_wait = 0, n_err = 0;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) wait_cnt <= 0;
    else         wait_cnt <= (psel_i && penable_i && !pready_o) ? wait_cnt + 1 : 0;
  end
  always @(posedge clk_i) begin
    if (rst_ni && psel_i && penable_i) begin
      if (!pready_o)     n_wait <= n_wait + 1;
      else if (pwrite_i) n_wr   <= n_wr + 1;
      else               n_rd   <= n_rd + 1;
      if (pready_o && pslverr_o) n_err <= n_err + 1;
    end
  end
  final $display("SVA-STAT %m: wr=%0d rd=%0d wait=%0d slverr=%0d", n_wr, n_rd, n_wait, n_err);

  // 4.1 Reset: bus in IDLE
  a_idle_in_reset: assert property (@(posedge clk_i) !rst_ni |-> (psel_i !== 1'b1 && penable_i !== 1'b1))
    else $error("SVA: [APB 4.1] PSEL/PENABLE High during reset (%m)");

  // 4.1 SETUP lasts one cycle and is always followed by ACCESS
  a_setup_then_access: assert property (@(posedge clk_i) disable iff (!rst_ni || amba_sva_pkg::apb_inject != 0)
    (psel_i && !penable_i) |=> (psel_i && penable_i))
    else $error("SVA: [APB 4.1] SETUP not followed by ACCESS (%m)");

  // 4.1 A transfer starts in SETUP: PENABLE Low in the first PSEL cycle
  a_first_cycle_setup: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (psel_i && !$past(psel_i)) |-> !penable_i)
    else $error("SVA: [APB 4.1] PENABLE High in the first PSEL cycle (%m)");

  // 3.1.2 Wait states: stay in ACCESS until PREADY
  a_hold_until_ready: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (psel_i && penable_i && !pready_o) |=> (psel_i && penable_i))
    else $error("SVA: [APB 3.1.2] ACCESS left before PREADY (%m)");

  // 4.1 PENABLE goes Low after the transfer completes
  a_penable_low_after: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (psel_i && penable_i && pready_o) |=> !penable_i)
    else $error("SVA: [APB 4.1] PENABLE still High after the transfer (%m)");

  // 3.1 Address, direction, data and strobes stable from SETUP to the end of ACCESS
  a_stable_in_access: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (psel_i && penable_i) |-> ($stable(paddr_i) && $stable(pwrite_i) && $stable(pwdata_i) && $stable(pstrb_i)))
    else $error("SVA: [APB 3.1] PADDR/PWRITE/PWDATA/PSTRB changed in ACCESS (%m)");

  // 3.2 No write strobes on a read
  a_read_no_strb: assert property (@(posedge clk_i) disable iff (!rst_ni || amba_sva_pkg::apb_inject != 0)
    (psel_i && !pwrite_i) |-> (pstrb_i == 4'b0000))
    else $error("SVA: [APB 3.2] PSTRB not zero on a read (%m)");

  // Control known while selected
  a_ctrl_known: assert property (@(posedge clk_i) disable iff (!rst_ni)
    psel_i |-> !$isunknown({penable_i, pwrite_i, paddr_i, pstrb_i}))
    else $error("SVA: [APB 2] PENABLE/PWRITE/PADDR/PSTRB unknown while PSEL is High (%m)");

  // Slave: PREADY and PSLVERR known while selected
  a_pready_known: assert property (@(posedge clk_i) disable iff (!rst_ni)
    psel_i |-> !$isunknown({pready_o, pslverr_o}))
    else $error("SVA: [APB 2] PREADY/PSLVERR unknown while PSEL is High (%m)");

  // 3.3 Read data known in the last ACCESS cycle of a read
  a_prdata_known: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (psel_i && penable_i && !pwrite_i && pready_o) |-> !$isunknown(prdata_o))
    else $error("SVA: [APB 3.3] PRDATA unknown in read ACCESS (%m)");

  // 3.4 PSLVERR only in the last ACCESS cycle
  a_pslverr_in_access: assert property (@(posedge clk_i) disable iff (!rst_ni)
    pslverr_o |-> (psel_i && penable_i && pready_o))
    else $error("SVA: [APB 3.4] PSLVERR outside the last ACCESS cycle (%m)");

  // Recommended: bounded number of wait states
  a_max_wait: assert property (@(posedge clk_i) disable iff (!rst_ni)
    wait_cnt < MAX_WAIT)
    else $error("SVA: [APB REC] PREADY Low for %0d cycles (%m)", MAX_WAIT);

endmodule
