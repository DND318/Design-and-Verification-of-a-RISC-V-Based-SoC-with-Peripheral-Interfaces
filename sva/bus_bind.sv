bind axi_lite_master axi_lite_sva u_axi_sva (
  .aclk(clk_i), .aresetn(rst_ni), .awaddr(m_awaddr_o), .awprot(m_awprot_o),
  .awvalid(m_awvalid_o), .awready(m_awready_i), .wdata(m_wdata_o), .wstrb(m_wstrb_o),
  .wvalid(m_wvalid_o), .wready(m_wready_i), .bresp(m_bresp_i), .bvalid(m_bvalid_i),
  .bready(m_bready_o), .araddr(m_araddr_o), .arprot(m_arprot_o), .arvalid(m_arvalid_o),
  .arready(m_arready_i), .rdata(m_rdata_i), .rresp(m_rresp_i), .rvalid(m_rvalid_i),
  .rready(m_rready_o)
);
bind axi_lite_xbar_1x2 axi_lite_sva u_axi_sva (
  .aclk(clk_i), .aresetn(rst_ni), .awaddr(s_awaddr_i), .awprot(s_awprot_i),
  .awvalid(s_awvalid_i), .awready(s_awready_o), .wdata(s_wdata_i), .wstrb(s_wstrb_i),
  .wvalid(s_wvalid_i), .wready(s_wready_o), .bresp(s_bresp_o), .bvalid(s_bvalid_o),
  .bready(s_bready_i), .araddr(s_araddr_i), .arprot(s_arprot_i), .arvalid(s_arvalid_i),
  .arready(s_arready_o), .rdata(s_rdata_o), .rresp(s_rresp_o), .rvalid(s_rvalid_o),
  .rready(s_rready_i)
);
bind axi_lite_sram axi_lite_sva u_axi_sva (
  .aclk(clk_i), .aresetn(rst_ni), .awaddr(s_awaddr_i), .awprot(s_awprot_i),
  .awvalid(s_awvalid_i), .awready(s_awready_o), .wdata(s_wdata_i), .wstrb(s_wstrb_i),
  .wvalid(s_wvalid_i), .wready(s_wready_o), .bresp(s_bresp_o), .bvalid(s_bvalid_o),
  .bready(s_bready_i), .araddr(s_araddr_i), .arprot(s_arprot_i), .arvalid(s_arvalid_i),
  .arready(s_arready_o), .rdata(s_rdata_o), .rresp(s_rresp_o), .rvalid(s_rvalid_o),
  .rready(s_rready_i)
);
