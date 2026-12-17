// APB interface (16 slots)
`timescale 1ns/1ps
interface apbs_if (input logic clk, input logic rst_n);
  logic [15:0]  psel;
  logic         penable, pwrite;
  logic [11:0]  paddr;
  logic [31:0]  pwdata;
  logic [3:0]   pstrb;
  logic [2:0]   pprot;
  logic [511:0] prdata;
  logic [15:0]  pready, pslverr;

  clocking drv_cb @(posedge clk);
    default input #1step output #1;
    input  psel, penable, pwrite, paddr, pwdata, pstrb, pprot;
    output prdata, pready, pslverr;
  endclocking

  clocking mon_cb @(posedge clk);
    default input #1step;
    input psel, penable, pwrite, paddr, pwdata, pstrb, pprot, prdata, pready, pslverr;
  endclocking
endinterface
