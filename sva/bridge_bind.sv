bind axi_lite_to_apb axi_lite_sva u_axi_sva (
  .aclk(clk_i), .aresetn(rst_ni), .awaddr(s_awaddr_i), .awprot(s_awprot_i),
  .awvalid(s_awvalid_i), .awready(s_awready_o), .wdata(s_wdata_i), .wstrb(s_wstrb_i),
  .wvalid(s_wvalid_i), .wready(s_wready_o), .bresp(s_bresp_o), .bvalid(s_bvalid_o),
  .bready(s_bready_i), .araddr(s_araddr_i), .arprot(s_arprot_i), .arvalid(s_arvalid_i),
  .arready(s_arready_o), .rdata(s_rdata_o), .rresp(s_rresp_o), .rvalid(s_rvalid_o),
  .rready(s_rready_i)
);
bind axi_lite_to_apb apb_master_sva #(.SLOT_EN(SLOT_EN)) u_apb_sva (.*);
