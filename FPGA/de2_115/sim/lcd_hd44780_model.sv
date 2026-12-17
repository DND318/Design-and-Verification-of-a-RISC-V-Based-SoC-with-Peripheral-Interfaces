`timescale 1ns/1ps
// HD44780 16x2 character LCD model (4-bit, write only), timing checks from the Hitachi datasheet.
module lcd_hd44780_model (
  input wire [7:0] lcd_data,
  input wire       lcd_en,
  input wire       lcd_rs,
  input wire       lcd_rw,
  input wire       lcd_on
);

  localparam realtime T_PW_EN    = 450ns;      // EN high pulse width
  localparam realtime T_SETUP    = 60ns;       // RS/RW set-up before EN rises (tAS 40 ns)
  localparam realtime T_EXEC     = 37us;       // most instructions and data writes
  localparam realtime T_CLEAR    = 1520us;     // clear display / return home
  localparam realtime T_POWER_ON = 40ms;       // wait after power on (Vcc > 2.7 V)

  byte     ddram [0:127];
  int      addr      = 0;
  bit      four_bit  = 1'b0;      // after power on the controller is in 8-bit mode
  bit      have_high = 1'b0;      // first nibble of a byte received
  logic [3:0] high_nib;
  realtime busy_until = 0;
  realtime t_en_rise  = 0;
  realtime t_rs_change = 0;
  int      errors    = 0;
  int      n_cmd     = 0;
  int      n_data    = 0;
  bit      display_on = 1'b0;

  event    row_written;           // a write landed in the last column of a row
  int      last_row;

  initial for (int i = 0; i < 128; i++) ddram[i] = 8'h20;

  function automatic string row_text(int row);
    string s = "";
    for (int i = 0; i < 16; i++) s = {s, string'(ddram[(row ? 8'h40 : 8'h00) + i])};
    return s;
  endfunction

  task automatic check_ready(string what);
    if ($realtime < T_POWER_ON) begin
      $display("[%0t] LCD ERROR: %s %0.1f ms after power on (needs 40 ms)", $time, what, $realtime / 1ms);
      errors++;
    end else if ($realtime < busy_until) begin
      $display("[%0t] LCD ERROR: %s while busy (%0.1f us early)", $time, what, (busy_until - $realtime) / 1us);
      errors++;
    end
  endtask

  task automatic exec_cmd(logic [7:0] c);
    n_cmd++;
    busy_until = $realtime + T_EXEC;
    if (c == 8'h01) begin                              // clear display
      for (int i = 0; i < 128; i++) ddram[i] = 8'h20;
      addr = 0;
      busy_until = $realtime + T_CLEAR;
    end else if (c[7:1] == 7'b0000001) begin           // return home
      addr = 0;
      busy_until = $realtime + T_CLEAR;
    end else if (c[7]) begin                           // set DDRAM address
      addr = int'(c[6:0]);
    end else if (c[7:5] == 3'b001) begin               // function set
      // A full 4-bit function set must also select 2 lines (N = 1); the single
      // nibble 0x2 sent in 8-bit mode during initialisation is exempt
      if (four_bit && c[4] == 1'b0 && c[3] != 1'b1) begin
        $display("[%0t] LCD ERROR: function set 0x%02h is not 2-line", $time, c);
        errors++;
      end
      four_bit = !c[4];
    end else if (c[7:3] == 5'b00001) begin             // display on/off
      display_on = c[2];
    end
  endtask

  task automatic exec_data(logic [7:0] d);
    n_data++;
    busy_until = $realtime + T_EXEC;
    ddram[addr] = byte'(d);
    if (addr == 8'h0F || addr == 8'h4F) begin
      last_row = (addr == 8'h4F);
      -> row_written;
    end
    addr = (addr + 1) & 8'h7F;
  endtask

  always @(lcd_rs) t_rs_change = $realtime;

  always @(posedge lcd_en) begin
    t_en_rise = $realtime;
    if ($realtime - t_rs_change < T_SETUP && t_rs_change > 0) begin
      $display("[%0t] LCD ERROR: RS changed %0.0f ns before EN rose", $time, ($realtime - t_rs_change) / 1ns);
      errors++;
    end
  end

  // The controller latches the bus on the falling edge of EN
  always @(negedge lcd_en) begin
    if ($realtime - t_en_rise < T_PW_EN) begin
      $display("[%0t] LCD ERROR: EN pulse %0.0f ns (needs 450 ns)", $time, ($realtime - t_en_rise) / 1ns);
      errors++;
    end
    if (lcd_rw) begin
      $display("[%0t] LCD ERROR: read cycle (RW = 1) not expected", $time);
      errors++;
    end else if (!four_bit) begin
      // 8-bit mode: only DB7..DB4 are wired, the low nibble reads as 0
      check_ready("8-bit command");
      if (!lcd_rs) exec_cmd({lcd_data[7:4], 4'b0000});
      have_high = 1'b0;
    end else if (!have_high) begin
      high_nib  = lcd_data[7:4];
      have_high = 1'b1;
    end else begin
      have_high = 1'b0;
      check_ready(lcd_rs ? "data write" : "command");
      if (lcd_rs) exec_data({high_nib, lcd_data[7:4]});
      else        exec_cmd({high_nib, lcd_data[7:4]});
    end
  end

  initial begin
    #1;
    if (lcd_on !== 1'b1) begin
      $display("[%0t] LCD ERROR: LCD_ON is not 1", $time);
      errors++;
    end
  end

endmodule
