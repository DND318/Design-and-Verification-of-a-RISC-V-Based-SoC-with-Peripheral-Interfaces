`timescale 1ns/1ps
// Behavioural model of an SSD1306 128 x 64 OLED controller on I2C (NFP1315-61A module), from the datasheet
module ssd1306_model #(
  parameter logic [6:0] DEV_ADDR = 7'h3C,
  parameter int         TAA_NS   = 40
) (
  input  wire  scl_i,
  input  wire  sda_i,
  output logic sda_drive_low_o
);
  `include "font5x7.svh"

  logic [7:0] ram [0:7][0:127];
  int  st = 0;
  int  cnt = 0;
  logic [7:0] shreg = 8'h00;
  int  col = 0, col_lo = 0, col_hi = 127, page = 0, pg_lo = 0, pg_hi = 7, mode = 2;
  bit  display_on = 1'b0;
  int  pend = 0;
  int  npar = 0;
  int  n_data = 0, n_cmd = 0;
  event row_written;
  int  last_page = 0;

  initial begin
    sda_drive_low_o = 1'b0;
    foreach (ram[p, c]) ram[p][c] = 8'h00;
  end

  task automatic drive(input bit low);
    #(TAA_NS);
    sda_drive_low_o = low;
  endtask

  task automatic command(input logic [7:0] b);
    n_cmd++;
    if (npar > 0) begin
      case (pend)
        8'h20: mode = b[1:0];
        8'h21: if (npar == 2) begin col_lo = b[6:0]; col = b[6:0]; end else col_hi = b[6:0];
        8'h22: if (npar == 2) begin pg_lo = b[2:0]; page = b[2:0]; end else pg_hi = b[2:0];
        default: ;
      endcase
      npar--;
      return;
    end
    pend = b;
    case (b)
      8'h21, 8'h22: npar = 2;
      8'h20, 8'h81, 8'h8D, 8'hA8, 8'hD3, 8'hD5, 8'hD9, 8'hDA, 8'hDB: npar = 1;
      8'hAE: display_on = 1'b0;
      8'hAF: display_on = 1'b1;
      default: npar = 0;
    endcase
  endtask

  task automatic data(input logic [7:0] b);
    n_data++;
    ram[page][col] = b;
    if (col == col_hi) begin
      last_page = page;
      ->row_written;
      col = col_lo;
      page = (page == pg_hi) ? pg_lo : page + 1;
    end else begin
      col = col + 1;
    end
  endtask

  function automatic string row_text(input int p);
    string s = "";
    for (int i = 0; i < 21; i++) begin
      byte ch = "?";
      for (int g = 0; g < 95; g++) begin
        bit same = 1'b1;
        for (int k = 0; k < 5; k++) if (ram[p][i * 6 + k] != FONT5X7[g][k]) same = 1'b0;
        if (same) begin ch = byte'(32 + g); break; end
      end
      s = {s, string'(ch)};
    end
    while (s.len() > 0 && s[s.len() - 1] == " ") s = s.substr(0, s.len() - 2);
    return s;
  endfunction

  task automatic dump(input string fname);
    int fd = $fopen(fname, "w");
    $fwrite(fd, "P1\n128 64\n");
    for (int y = 0; y < 64; y++) begin
      for (int x = 0; x < 128; x++) $fwrite(fd, "%0d ", ram[y / 8][x][y % 8]);
      $fwrite(fd, "\n");
    end
    $fclose(fd);
  endtask

  always @(negedge sda_i) if (scl_i === 1'b1) begin st = 1; cnt = 0; sda_drive_low_o = 1'b0; end
  always @(posedge sda_i) if (scl_i === 1'b1) begin st = 0; cnt = 0; sda_drive_low_o = 1'b0; end

  always @(posedge scl_i) if (st != 0) begin
    cnt = cnt + 1;
    if (cnt <= 8) shreg = {shreg[6:0], (sda_i === 1'b0) ? 1'b0 : 1'b1};
  end

  always @(negedge scl_i) if (st != 0) begin
    if (cnt == 8) begin
      bit ack = 1'b1;
      case (st)
        1: if (shreg != {DEV_ADDR, 1'b0}) begin ack = 1'b0; st = 0; end else st = 2;
        2: st = shreg[6] ? 4 : 3;
        3: command(shreg);
        4: data(shreg);
      endcase
      drive(ack);
    end else if (cnt == 9) begin
      cnt = 0;
      drive(1'b0);
    end
  end
endmodule
