`timescale 1ns/1ps
// AXI4-Lite protocol checker (AMBA AXI spec ARM IHI 0022, Part A3 and B1). One instance per AXI4-Lite link, bound in sva/bus_bind.sv and sva/bridge_bind.sv.
module axi_lite_sva #(
  parameter int MAX_WAIT = 1000
) (
  input logic        aclk,
  input logic        aresetn,
  input logic [31:0] awaddr,
  input logic [2:0]  awprot,
  input logic        awvalid,
  input logic        awready,
  input logic [31:0] wdata,
  input logic [3:0]  wstrb,
  input logic        wvalid,
  input logic        wready,
  input logic [1:0]  bresp,
  input logic        bvalid,
  input logic        bready,
  input logic [31:0] araddr,
  input logic [2:0]  arprot,
  input logic        arvalid,
  input logic        arready,
  input logic [31:0] rdata,
  input logic [1:0]  rresp,
  input logic        rvalid,
  input logic        rready
);

  wire aw_hs = awvalid && awready;
  wire w_hs  = wvalid && wready;
  wire b_hs  = bvalid && bready;
  wire ar_hs = arvalid && arready;
  wire r_hs  = rvalid && rready;

  int unsigned aw_cnt, w_cnt, b_cnt, ar_cnt, r_cnt;
  int unsigned aw_wait, w_wait, b_wait, ar_wait, r_wait;
  int unsigned aw_stall = 0, w_stall = 0, b_stall = 0, ar_stall = 0, r_stall = 0;

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      aw_cnt <= 0; w_cnt <= 0; b_cnt <= 0; ar_cnt <= 0; r_cnt <= 0;
      aw_wait <= 0; w_wait <= 0; b_wait <= 0; ar_wait <= 0; r_wait <= 0;
    end else begin
      if (aw_hs) aw_cnt <= aw_cnt + 1;
      if (w_hs)  w_cnt  <= w_cnt + 1;
      if (b_hs)  b_cnt  <= b_cnt + 1;
      if (ar_hs) ar_cnt <= ar_cnt + 1;
      if (r_hs)  r_cnt  <= r_cnt + 1;
      aw_wait <= (awvalid && !awready) ? aw_wait + 1 : 0;
      w_wait  <= (wvalid && !wready)   ? w_wait + 1  : 0;
      b_wait  <= (bvalid && !bready)   ? b_wait + 1  : 0;
      ar_wait <= (arvalid && !arready) ? ar_wait + 1 : 0;
      r_wait  <= (rvalid && !rready)   ? r_wait + 1  : 0;
    end
  end

  // stall cycles per channel, printed at the end to show which rules were exercised
  always @(posedge aclk) begin
    if (aresetn) begin
      if (awvalid && !awready) aw_stall <= aw_stall + 1;
      if (wvalid && !wready)   w_stall  <= w_stall + 1;
      if (bvalid && !bready)   b_stall  <= b_stall + 1;
      if (arvalid && !arready) ar_stall <= ar_stall + 1;
      if (rvalid && !rready)   r_stall  <= r_stall + 1;
    end
  end
  final $display("SVA-STAT %m: hs AW=%0d W=%0d B=%0d AR=%0d R=%0d stall AW=%0d W=%0d B=%0d AR=%0d R=%0d",
                 aw_cnt, w_cnt, b_cnt, ar_cnt, r_cnt, aw_stall, w_stall, b_stall, ar_stall, r_stall);

  // A3.1.2 Reset: VALID signals Low while ARESETn is Low
  ERRM_AWVALID_RESET: assert property (@(posedge aclk) !aresetn |-> (awvalid !== 1'b1))
    else $error("SVA: [AXI A3.1.2] AWVALID High during reset (%m)");
  ERRM_WVALID_RESET:  assert property (@(posedge aclk) !aresetn |-> (wvalid !== 1'b1))
    else $error("SVA: [AXI A3.1.2] WVALID High during reset (%m)");
  ERRM_ARVALID_RESET: assert property (@(posedge aclk) !aresetn |-> (arvalid !== 1'b1))
    else $error("SVA: [AXI A3.1.2] ARVALID High during reset (%m)");
  ERRS_BVALID_RESET:  assert property (@(posedge aclk) !aresetn |-> (bvalid !== 1'b1))
    else $error("SVA: [AXI A3.1.2] BVALID High during reset (%m)");
  ERRS_RVALID_RESET:  assert property (@(posedge aclk) !aresetn |-> (rvalid !== 1'b1))
    else $error("SVA: [AXI A3.1.2] RVALID High during reset (%m)");

  // VALID and READY never X/Z out of reset
  ERRM_VALID_X: assert property (@(posedge aclk) disable iff (!aresetn)
    !$isunknown({awvalid, wvalid, arvalid, bready, rready}))
    else $error("SVA: [AXI A3.2.1] master VALID/READY unknown (%m)");
  ERRS_VALID_X: assert property (@(posedge aclk) disable iff (!aresetn)
    !$isunknown({awready, wready, arready, bvalid, rvalid}))
    else $error("SVA: [AXI A3.2.1] slave VALID/READY unknown (%m)");

  // A3.2.1 Once VALID is asserted it stays asserted until the handshake
  ERRM_AWVALID_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (awvalid && !awready) |=> awvalid)
    else $error("SVA: [AXI A3.2.1] AWVALID dropped before AWREADY (%m)");
  ERRM_WVALID_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (wvalid && !wready) |=> wvalid)
    else $error("SVA: [AXI A3.2.1] WVALID dropped before WREADY (%m)");
  ERRM_ARVALID_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (arvalid && !arready) |=> arvalid)
    else $error("SVA: [AXI A3.2.1] ARVALID dropped before ARREADY (%m)");
  ERRS_BVALID_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (bvalid && !bready) |=> bvalid)
    else $error("SVA: [AXI A3.2.1] BVALID dropped before BREADY (%m)");
  ERRS_RVALID_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (rvalid && !rready) |=> rvalid)
    else $error("SVA: [AXI A3.2.1] RVALID dropped before RREADY (%m)");

  // A3.2.1 Information on a channel is stable while VALID is High and READY is Low
  ERRM_AW_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (awvalid && !awready) |=> $stable({awaddr, awprot}))
    else $error("SVA: [AXI A3.2.1] AWADDR/AWPROT changed while waiting for AWREADY (%m)");
  ERRM_W_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (wvalid && !wready) |=> $stable({wdata, wstrb}))
    else $error("SVA: [AXI A3.2.1] WDATA/WSTRB changed while waiting for WREADY (%m)");
  ERRM_AR_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (arvalid && !arready) |=> $stable({araddr, arprot}))
    else $error("SVA: [AXI A3.2.1] ARADDR/ARPROT changed while waiting for ARREADY (%m)");
  ERRS_B_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (bvalid && !bready) |=> $stable(bresp))
    else $error("SVA: [AXI A3.2.1] BRESP changed while waiting for BREADY (%m)");
  ERRS_R_STABLE: assert property (@(posedge aclk) disable iff (!aresetn)
    (rvalid && !rready) |=> $stable({rdata, rresp}))
    else $error("SVA: [AXI A3.2.1] RDATA/RRESP changed while waiting for RREADY (%m)");

  // Control information known while VALID is High
  ERRM_AW_X: assert property (@(posedge aclk) disable iff (!aresetn)
    awvalid |-> !$isunknown({awaddr, awprot}))
    else $error("SVA: [AXI A3.2.1] AWADDR/AWPROT unknown while AWVALID (%m)");
  ERRM_W_X: assert property (@(posedge aclk) disable iff (!aresetn)
    wvalid |-> !$isunknown(wstrb))
    else $error("SVA: [AXI A3.2.1] WSTRB unknown while WVALID (%m)");
  ERRM_AR_X: assert property (@(posedge aclk) disable iff (!aresetn)
    arvalid |-> !$isunknown({araddr, arprot}))
    else $error("SVA: [AXI A3.2.1] ARADDR/ARPROT unknown while ARVALID (%m)");
  ERRS_B_X: assert property (@(posedge aclk) disable iff (!aresetn)
    bvalid |-> !$isunknown(bresp))
    else $error("SVA: [AXI A3.2.1] BRESP unknown while BVALID (%m)");
  ERRS_R_X: assert property (@(posedge aclk) disable iff (!aresetn)
    rvalid |-> !$isunknown(rresp))
    else $error("SVA: [AXI A3.2.1] RRESP unknown while RVALID (%m)");

  // A3.3.1 Write response only after both the AW and the W handshake
  ERRS_BVALID_AFTER_AW: assert property (@(posedge aclk) disable iff (!aresetn)
    bvalid |-> (aw_cnt > b_cnt))
    else $error("SVA: [AXI A3.3.1] BVALID before the AW handshake (%m)");
  ERRS_BVALID_AFTER_W: assert property (@(posedge aclk) disable iff (!aresetn)
    bvalid |-> (w_cnt > b_cnt))
    else $error("SVA: [AXI A3.3.1] BVALID before the W handshake (%m)");

  // A3.3.1 Read data only after the AR handshake
  ERRS_RVALID_AFTER_AR: assert property (@(posedge aclk) disable iff (!aresetn)
    rvalid |-> (ar_cnt > r_cnt))
    else $error("SVA: [AXI A3.3.1] RVALID before the AR handshake (%m)");

  // B1.1 AXI4-Lite does not support exclusive accesses: no EXOKAY
  ERRS_BRESP_EXOKAY: assert property (@(posedge aclk) disable iff (!aresetn)
    bvalid |-> (bresp != 2'b01))
    else $error("SVA: [AXI B1.1] EXOKAY on BRESP (%m)");
  ERRS_RRESP_EXOKAY: assert property (@(posedge aclk) disable iff (!aresetn)
    rvalid |-> (rresp != 2'b01))
    else $error("SVA: [AXI B1.1] EXOKAY on RRESP (%m)");

  // Recommended: no channel waits for READY longer than MAX_WAIT cycles
  RECS_MAX_WAIT: assert property (@(posedge aclk) disable iff (!aresetn)
    (aw_wait < MAX_WAIT) && (w_wait < MAX_WAIT) && (ar_wait < MAX_WAIT))
    else $error("SVA: [AXI REC] slave READY not given within %0d cycles (%m)", MAX_WAIT);
  RECM_MAX_WAIT: assert property (@(posedge aclk) disable iff (!aresetn)
    (b_wait < MAX_WAIT) && (r_wait < MAX_WAIT))
    else $error("SVA: [AXI REC] master BREADY/RREADY not given within %0d cycles (%m)", MAX_WAIT);

endmodule
