// AXI4-Lite interface
`timescale 1ns/1ps
interface axil_if (input logic clk, input logic rst_n);
  logic [31:0] awaddr;  logic [2:0] awprot; logic awvalid, awready;
  logic [31:0] wdata;   logic [3:0] wstrb;  logic wvalid,  wready;
  logic [1:0]  bresp;   logic       bvalid, bready;
  logic [31:0] araddr;  logic [2:0] arprot; logic arvalid, arready;
  logic [31:0] rdata;   logic [1:0] rresp;  logic rvalid,  rready;

  clocking drv_cb @(posedge clk);
    default input #1step output #1;
    output awaddr, awprot, awvalid, wdata, wstrb, wvalid, bready, araddr, arprot, arvalid, rready;
    input  awready, wready, bresp, bvalid, arready, rdata, rresp, rvalid;
  endclocking

  clocking mon_cb @(posedge clk);
    default input #1step;
    input awaddr, awprot, awvalid, awready, wdata, wstrb, wvalid, wready, bresp, bvalid, bready,
          araddr, arprot, arvalid, arready, rdata, rresp, rvalid, rready;
  endclocking
endinterface
