// bridge UVM top
`timescale 1ns/1ps
module tb_top_bridge;
  import uvm_pkg::*;
  import bridge_test_pkg::*;

  logic clk = 1'b0;
  logic rst_n = 1'b0;

  always #5 clk = ~clk;

  initial begin
    repeat (5) @(posedge clk);
    rst_n <= 1'b1;
  end

  axil_if axi (.clk(clk), .rst_n(rst_n));
  apbs_if apb (.clk(clk), .rst_n(rst_n));

  axi_lite_to_apb #(.SLOT_EN(16'h003F)) dut (
    .clk_i       (clk),
    .rst_ni      (rst_n),
    .s_awaddr_i  (axi.awaddr),
    .s_awprot_i  (axi.awprot),
    .s_awvalid_i (axi.awvalid),
    .s_awready_o (axi.awready),
    .s_wdata_i   (axi.wdata),
    .s_wstrb_i   (axi.wstrb),
    .s_wvalid_i  (axi.wvalid),
    .s_wready_o  (axi.wready),
    .s_bresp_o   (axi.bresp),
    .s_bvalid_o  (axi.bvalid),
    .s_bready_i  (axi.bready),
    .s_araddr_i  (axi.araddr),
    .s_arprot_i  (axi.arprot),
    .s_arvalid_i (axi.arvalid),
    .s_arready_o (axi.arready),
    .s_rdata_o   (axi.rdata),
    .s_rresp_o   (axi.rresp),
    .s_rvalid_o  (axi.rvalid),
    .s_rready_i  (axi.rready),
    .psel_o      (apb.psel),
    .penable_o   (apb.penable),
    .pwrite_o    (apb.pwrite),
    .paddr_o     (apb.paddr),
    .pwdata_o    (apb.pwdata),
    .pstrb_o     (apb.pstrb),
    .pprot_o     (apb.pprot),
    .prdata_i    (apb.prdata),
    .pready_i    (apb.pready),
    .pslverr_i   (apb.pslverr)
  );

  initial begin
    uvm_config_db#(virtual axil_if)::set(null, "*", "axi_vif", axi);
    uvm_config_db#(virtual apbs_if)::set(null, "*", "apb_vif", apb);
    run_test();
  end
endmodule
