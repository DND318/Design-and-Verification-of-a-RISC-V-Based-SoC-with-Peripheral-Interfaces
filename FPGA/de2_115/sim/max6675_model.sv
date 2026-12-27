`timescale 1ns/1ps
// Behavioural model of the Maxim MAX6675 thermocouple-to-digital converter, from the datasheet
module max6675_model #(
  parameter int TDO_NS = 50
) (
  input  wire        sck_i,
  input  wire        cs_ni,
  output logic       so_o,
  input  wire [11:0] temp_q_i,
  input  wire        open_i
);
  int          n_reads = 0;
  logic [15:0] sh;
  wire  [15:0] word = {1'b0, temp_q_i, open_i, 2'b00};

  initial so_o = 1'bz;

  always @(negedge cs_ni) begin
    sh = word;
    n_reads++;
    #(TDO_NS) so_o = sh[15];
  end
  always @(posedge cs_ni) so_o = 1'bz;
  always @(negedge sck_i) if (cs_ni === 1'b0) begin
    sh = {sh[14:0], 1'b0};
    #(TDO_NS) if (cs_ni === 1'b0) so_o = sh[15];
  end
endmodule
