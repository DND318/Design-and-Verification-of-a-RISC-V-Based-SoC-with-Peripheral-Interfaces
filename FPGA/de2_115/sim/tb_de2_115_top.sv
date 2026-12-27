`timescale 1ns/1ps
// Board-level TB: de2_115_top + de2_demo firmware, LCD, RTC, EEPROM, OLED and MAX6675 models
`ifndef PROG_PREFIX
  `define PROG_PREFIX "build/de2_demo_sim"
`endif
module tb_de2_115_top;

  localparam int BAUD_NS = 8680;

  logic        clk = 1'b0;
  logic [3:0]  key = 4'hF;
  logic [17:0] sw  = '0;
  logic        uart_rxd = 1'b1;
  logic        ex_rxd   = 1'b1;
  wire         ex_txd;
  wire  [17:0] ledr;
  wire  [8:0]  ledg;
  wire         uart_txd;
  wire         eep_scl;
  wire         eep_sda;
  wire         hdr_scl, hdr_sda;
  wire         hdr_sck, hdr_so, hdr_cs_n;
  wire         sd_clk, sd_cmd;
  wire  [3:0]  sd_dat;
  wire  [7:0]  lcd_data;
  wire         lcd_en, lcd_rw, lcd_rs, lcd_on, lcd_blon;

  int unsigned errors = 0;
  int          lb;
  string       rows[$];

  always #10 clk = ~clk;

  de2_115_top #(
    .INIT_FILE_B0 ({`PROG_PREFIX, ".b0.hex"}),
    .INIT_FILE_B1 ({`PROG_PREFIX, ".b1.hex"}),
    .INIT_FILE_B2 ({`PROG_PREFIX, ".b2.hex"}),
    .INIT_FILE_B3 ({`PROG_PREFIX, ".b3.hex"})
  ) dut (
    .CLOCK_50     (clk),
    .KEY          (key),
    .SW           (sw),
    .LEDR         (ledr),
    .LEDG         (ledg),
    .UART_RXD     (uart_rxd),
    .UART_TXD     (uart_txd),
    .EX_UART_RXD  (ex_rxd),
    .EX_UART_TXD  (ex_txd),
    .EEP_I2C_SCLK (eep_scl),
    .EEP_I2C_SDAT (eep_sda),
    .HDR_I2C_SCL  (hdr_scl),
    .HDR_I2C_SDA  (hdr_sda),
    .HDR_SPI_SCK  (hdr_sck),
    .HDR_SPI_SO   (hdr_so),
    .HDR_SPI_CS_N (hdr_cs_n),
    .SD_CLK       (sd_clk),
    .SD_CMD       (sd_cmd),
    .SD_DAT       (sd_dat),
    .LCD_DATA     (lcd_data),
    .LCD_EN       (lcd_en),
    .LCD_RW       (lcd_rw),
    .LCD_RS       (lcd_rs),
    .LCD_ON       (lcd_on),
    .LCD_BLON     (lcd_blon)
  );

  pullup (eep_sda);

  wire eeprom_low, rtc_low, oled_low;
  pullup (hdr_sda);
  assign hdr_sda = (eeprom_low | rtc_low | oled_low) ? 1'b0 : 1'bz;

  i2c_eeprom_24lc32a #(.DEV_ADDR(7'h50)) u_eeprom (
    .scl_i           (hdr_scl),
    .sda_i           (hdr_sda),
    .sda_drive_low_o (eeprom_low)
  );
  ds1307_model u_rtc (
    .scl_i           (hdr_scl),
    .sda_i           (hdr_sda),
    .sda_drive_low_o (rtc_low)
  );
  ssd1306_model u_oled (
    .scl_i           (hdr_scl),
    .sda_i           (hdr_sda),
    .sda_drive_low_o (oled_low)
  );

  pullup (hdr_so);
  logic [11:0] tc_temp;
  logic        tc_open;
  max6675_model u_tc (
    .sck_i    (hdr_sck),
    .cs_ni    (hdr_cs_n),
    .so_o     (hdr_so),
    .temp_q_i (tc_temp),
    .open_i   (tc_open)
  );

  pullup (sd_dat[0]);
  pullup (sd_dat[1]);
  pullup (sd_dat[2]);

  lcd_hd44780_model u_lcd (
    .lcd_data (lcd_data),
    .lcd_en   (lcd_en),
    .lcd_rs   (lcd_rs),
    .lcd_rw   (lcd_rw),
    .lcd_on   (lcd_on)
  );

  always @(u_lcd.row_written) begin
    $display("[%8.3f ms] LCD | %s | %s |", $realtime / 1ms, u_lcd.row_text(0), u_lcd.row_text(1));
    if (u_lcd.last_row == 1) rows.push_back(u_lcd.row_text(1));
  end

  always @(uart_txd or ex_txd)
    if (uart_txd !== ex_txd) begin
      $display("[%0t] CHECK ERROR: UART_TXD and EX_UART_TXD differ", $time);
      errors++;
    end

  string line = "";
  initial begin : uart_term
    logic [7:0] ch;
    forever begin
      @(negedge ex_txd);
      #(BAUD_NS / 2);
      if (ex_txd != 1'b0) continue;
      for (int b = 0; b < 8; b++) begin
        #(BAUD_NS);
        ch[b] = ex_txd;
      end
      #(BAUD_NS);
      if (ch == 8'h0A) begin
        $display("[%8.3f ms] UART: %s", $realtime / 1ms, line);
        line = "";
      end else if (ch != 8'h0D) begin
        line = {line, string'(ch)};
      end
    end
  end

  task automatic uart_send(byte c);
    ex_rxd = 1'b0;
    #(BAUD_NS);
    for (int b = 0; b < 8; b++) begin
      ex_rxd = c[b];
      #(BAUD_NS);
    end
    ex_rxd = 1'b1;
    #(BAUD_NS);
  endtask

  task automatic uart_send_line(string s, int eol = 0);
    foreach (s[i]) uart_send(s[i]);
    if (eol != 2) uart_send(8'h0D);
    if (eol != 0) uart_send(8'h0A);
  endtask

  task automatic expect_row(string want, int timeout_ms);
    realtime t_end = $realtime + timeout_ms * 1ms;
    forever begin
      while (rows.size() > 0) begin
        string got = rows.pop_front();
        if (got.substr(0, want.len() - 1) == want) begin
          $display("[%8.3f ms] CHECK PASS: LCD row 2 \"%s\"", $realtime / 1ms, want);
          return;
        end
      end
      if ($realtime > t_end) begin
        $display("[%8.3f ms] CHECK ERROR: LCD row 2 never showed \"%s\"", $realtime / 1ms, want);
        errors++;
        return;
      end
      #(10us);
    end
  endtask

  task automatic expect_oled(int p, string want, int timeout_ms);
    realtime t_end = $realtime + timeout_ms * 1ms;
    forever begin
      string got = u_oled.row_text(p);
      if (got.len() >= want.len() && got.substr(0, want.len() - 1) == want) begin
        $display("[%8.3f ms] CHECK PASS: OLED row %0d \"%s\"", $realtime / 1ms, p, got);
        return;
      end
      if ($realtime > t_end) begin
        $display("[%8.3f ms] CHECK ERROR: OLED row %0d is \"%s\", expected \"%s\"", $realtime / 1ms, p, got, want);
        errors++;
        return;
      end
      #(20us);
    end
  endtask

  task automatic press_key1();
    key[1] = 1'b0;
    #(20us);
    key[1] = 1'b1;
  endtask

  logic [31:0] sp_min = 32'h4000;
  always @(posedge clk) begin
    automatic logic [31:0] sp = dut.u_soc.u_cpu.u_core.u_regfile.regs_q[2];
    if (sp != 0 && sp < sp_min) sp_min = sp;
  end

  task automatic finish();
    $display("Stack: lowest sp 0x%04h, %0d bytes used", sp_min, 32'h4000 - sp_min);
    errors += u_lcd.errors;
    $display("LCD model: %0d commands, %0d data writes, %0d timing/protocol errors",
             u_lcd.n_cmd, u_lcd.n_data, u_lcd.errors);
    $display("OLED model: %0d commands, %0d data bytes, display %s", u_oled.n_cmd, u_oled.n_data,
             u_oled.display_on ? "on" : "off");
    for (int p = 0; p < 8; p++) $display("  OLED row %0d | %s", p, u_oled.row_text(p));
    u_oled.dump($sformatf("build/oled_status_lb%0d.pbm", lb));
    $display("MAX6675 model: %0d reads", u_tc.n_reads);
    if (ledr[1] !== sw[7]) begin
      $display("CHECK ERROR: LEDR[1] (loopback LED) = %b, SW[7] = %b", ledr[1], sw[7]);
      errors++;
    end
    if (errors == 0) $display("TEST PASSED");
    else             $display("TEST FAILED");
    $finish;
  endtask

  initial begin
    tc_temp = 12'd105;
    tc_open = 1'b0;
    if (!$value$plusargs("LB=%d", lb)) lb = 0;
    sw[7] = (lb != 0);
    $display("program %s, SW[7] (loopback) = %0d", `PROG_PREFIX, lb);

    expect_row(lb ? "PASS 4/4 ALL" : "PASS 3/3 SW7=LB", 300);

    expect_oled(0, "RISC-V SoC  DE2-115", 100);
    expect_oled(2, "Time  00:0", 50);
    expect_oled(3, "Date  01/01/2026", 50);
    expect_oled(4, lb ? "Temp  no TC" : "Temp  26.25C", 50);
    expect_oled(6, lb ? "Test  PASS 4/4 ALL" : "Test  PASS 3/3 SW7=LB", 50);
    if (!lb) begin

      tc_temp = 12'd142;
      #1;
      expect_oled(4, "Temp  35.50C", 100);
      tc_open = 1'b1;
      #1;
      expect_oled(4, "Temp  TC open", 100);
      tc_open = 1'b0;
      tc_temp = 12'd105;
      #1;
    end

    press_key1();
    expect_row("= 2 ", 50);
    expect_row("= 15", 50);
    expect_row("= -4", 50);
    expect_row("= 60", 50);
    expect_row("= -3", 50);
    expect_row("= -1", 50);
    expect_row("= 0x00000010", 50);
    expect_row("= 0x12345000", 50);
    expect_row("taken", 50);
    expect_row("mem=00000055", 50);
    expect_row("= 0x00000055", 50);
    expect_row("= 0x000000", 50);
    expect_row("= -1", 50);
    expect_row("trap mcause 5", 50);
    expect_oled(1, "Step 14/14", 50);
    expect_oled(6, "lw 0x20000000", 10);
    expect_oled(7, "  trap mcause 5", 10);
    u_oled.dump($sformatf("build/oled_autorun_lb%0d.pbm", lb));
    expect_oled(0, "RISC-V SoC  DE2-115", 100);

    if (!lb) begin
      uart_send("H");
      uart_send("i");
      expect_row("Hi", 20);

      uart_send_line("c");
      expect_row("type on the PC", 50);
      uart_send_line("12 * 5");
      expect_row("= 60", 50);
      uart_send_line("-7 * 3");
      expect_row("= -21", 50);
      uart_send_line("0xF0 ^ 0xFF");
      expect_row("= 0x0000000F", 50);
      uart_send_line("100 / 0");
      expect_row("= -1", 50);
      sw[2] = 1'b1;
      expect_row("and", 50);
      uart_send_line("12 10");
      expect_row("= 0x00000008", 50);
      sw[2] = 1'b0;
      expect_row("add", 50);
      uart_send_line("sw 0x10005008 1");
      uart_send_line("lw 0x10005008");
      expect_row("= 0x00000000", 50);
      uart_send_line("lw 0x20000000");
      expect_row("trap mcause 5", 50);
      uart_send_line("addi 5 -3");
      expect_row("= 2 ", 50);
      uart_send_line("srai -16 2");
      expect_row("= 0xFFFFFFFC", 50);
      uart_send_line("lui 0x12345");
      expect_row("= 0x12345000", 50);
      uart_send_line("beq 7 7");
      expect_row("taken", 50);
      uart_send_line("bltu 7 -1");
      expect_row("taken", 50);
      uart_send_line("bne 7 7");
      expect_row("not taken", 50);
      uart_send_line("jal");
      expect_row("= 0x0000", 50);
      uart_send_line("csrrw mscratch 0x55");
      uart_send_line("csrr mscratch");
      expect_row("= 0x00000055", 50);
      uart_send_line("csrrw mstatus 0");
      uart_send_line("ecall");
      expect_row("trap mcause 11", 50);
      uart_send_line("fence");
      expect_row("done", 50);
      uart_send_line("q");
      expect_row("PASS 3/3 SW7=LB", 20);

      uart_send_line("t", 2);
      #(3ms);
      uart_send_line("123456 221226", 2);
      expect_oled(2, "Time  12:3", 50);
      expect_oled(3, "Date  22/12/2026", 50);

      uart_send_line("p", 1);
      #(3ms);
      uart_send_line("mul 6 7", 1);
      #(1ms);
      uart_send_line("sub 1 2", 1);
      #(1ms);
      uart_send_line("", 1);
      #(2ms);
      press_key1();
      expect_oled(1, "Step 2/2", 50);
      expect_oled(4, "mul 6 7", 10);
      expect_oled(5, "  = 42", 10);
      expect_oled(6, "sub 1 2", 10);
      expect_oled(7, "  = -1", 10);
      expect_oled(0, "RISC-V SoC  DE2-115", 100);
      uart_send_line("p", 2);
      #(3ms);
      uart_send_line("", 2);
    end

    #(1ms);
    sw[3] = 1'b1;
    expect_row("SW3 up, GPIO IRQ", 20);

    sw[0] = 1'b1;
    if (lb) begin
      expect_row("UART  LB PASS", 50);
      expect_row("SPI   LB PASS", 50);
    end else begin
      expect_row("UART  TX only", 50);
      expect_row("SPI   TC 26.25C", 50);
    end
    expect_row("I2C   EE PASS", 50);
    expect_row("TIMER PASS", 50);
    expect_row(lb ? "PASS 4/4 ALL" : "PASS 3/3 SW7=LB", 50);

    finish();
  end

  initial begin
    #(1500ms);
    $display("ERROR: global timeout");
    errors++;
    finish();
  end

  wire unused = &{1'b0, ledg, sd_clk, sd_cmd, sd_dat[3], lcd_blon};

endmodule
