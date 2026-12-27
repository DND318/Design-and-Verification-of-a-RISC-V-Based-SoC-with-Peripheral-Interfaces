`timescale 1ns/1ps
// Behavioural model of the Maxim DS1307 I2C real-time clock (Tiny RTC module), from the datasheet
module ds1307_model #(
  parameter logic [6:0] DEV_ADDR = 7'h68,
  parameter int         SEC_NS   = 10_000_000,
  parameter int         TAA_NS   = 40
) (
  input  wire  scl_i,
  input  wire  sda_i,
  output logic sda_drive_low_o
);
  logic [7:0] regs [0:63];
  int         st = 0;
  int         cnt = 0;
  logic [7:0] shreg = 8'h00, txbyte = 8'h00;
  logic [5:0] ptr = 6'd0;
  bit         mack = 1'b0;
  int         n_writes = 0;

  initial begin
    sda_drive_low_o = 1'b0;
    foreach (regs[i]) regs[i] = 8'h00;
    regs[0] = 8'h80;
    regs[3] = 8'h01; regs[4] = 8'h01; regs[5] = 8'h01;
  end

  function automatic logic [7:0] bcd_inc(input logic [7:0] v);
    return (v[3:0] == 4'd9) ? {v[7:4] + 4'd1, 4'd0} : v + 8'd1;
  endfunction

  always begin
    #(SEC_NS);
    if (!regs[0][7]) begin
      regs[0] = bcd_inc(regs[0]);
      if (regs[0] == 8'h60) begin
        regs[0] = 8'h00;
        regs[1] = bcd_inc(regs[1]);
        if (regs[1] == 8'h60) begin
          regs[1] = 8'h00;
          regs[2] = bcd_inc(regs[2]);
          if (regs[2] == 8'h24) regs[2] = 8'h00;
        end
      end
    end
  end

  task automatic drive(input bit low);
    #(TAA_NS);
    sda_drive_low_o = low;
  endtask

  always @(negedge sda_i) if (scl_i === 1'b1) begin st = 1; cnt = 0; sda_drive_low_o = 1'b0; end
  always @(posedge sda_i) if (scl_i === 1'b1) begin st = 0; cnt = 0; sda_drive_low_o = 1'b0; end

  always @(posedge scl_i) if (st != 0) begin
    cnt = cnt + 1;
    if (cnt <= 8) shreg = {shreg[6:0], (sda_i === 1'b0) ? 1'b0 : 1'b1};
    else if (st == 4) mack = (sda_i === 1'b0);
  end

  always @(negedge scl_i) if (st != 0) begin
    if (cnt == 8) begin
      if (st == 4) drive(1'b0);
      else begin
        bit ack = 1'b1;
        case (st)
          1: if (shreg[7:1] != DEV_ADDR) begin ack = 1'b0; st = 0; end
             else st = shreg[0] ? 4 : 2;
          2: begin ptr = shreg[5:0]; st = 3; end
          3: begin regs[ptr] = shreg; ptr = ptr + 6'd1; n_writes++; end
        endcase
        drive(ack);
      end
    end else if (cnt == 9) begin
      cnt = 0;
      if (st == 4 && mack) begin
        txbyte = regs[ptr];
        ptr = ptr + 6'd1;
        drive(!txbyte[7]);
      end else begin
        if (st == 4) st = 0;
        drive(1'b0);
      end
    end else if (st == 4) begin
      drive(!txbyte[7 - cnt]);
    end
  end
endmodule
