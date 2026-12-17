`timescale 1ns/1ps
// Board-level TB: de2_115_top + de2_demo firmware, LCD/EEPROM models, UART terminal, switches. +LB=0|1 sets SW[7].
`ifndef PROG_PREFIX
  `define PROG_PREFIX "build/de2_demo_sim"
`endif
module tb_de2_115_top;

  localparam int BAUD_NS = 8680;      // 115200 baud (firmware divider 433 -> 434 clocks)

  logic        clk = 1'b0;
  logic [3:0]  key = 4'hF;
  logic [17:0] sw  = '0;
  logic        uart_rxd = 1'b1;     // DB9 (RS-232), idle
  logic        ex_rxd   = 1'b1;     // header JP5 GPIO[0] from the USB-TTL cable
  wire         ex_txd;
  wire  [17:0] ledr;
  wire  [8:0]  ledg;
  wire         uart_txd;
  wire         eep_scl;
  wire         eep_sda;
  wire         sd_clk, sd_cmd;
  wire  [3:0]  sd_dat;
  wire  [7:0]  lcd_data;
  wire         lcd_en, lcd_rw, lcd_rs, lcd_on, lcd_blon;

  int unsigned errors = 0;
  int          lb;
  string       rows[$];                // every line written to LCD row 2

  always #10 clk = ~clk;               // CLOCK_50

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

  // ---------------- board models ----------------
  // I2C: pull-up on SDA, on-board 24LC32A EEPROM
  wire eeprom_low;
  pullup (eep_sda);
  assign eep_sda = eeprom_low ? 1'b0 : 1'bz;

  i2c_eeprom_24lc32a #(.DEV_ADDR(7'h50)) u_eeprom (
    .scl_i           (eep_scl),
    .sda_i           (eep_sda),
    .sda_drive_low_o (eeprom_low)
  );

  // SD slot without a card: DAT0 (MISO) pulled up, reads 0xFF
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

  // ---------------- UART terminal on the PC side (USB-TTL on header JP5) ----------------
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

  task automatic uart_send_line(string s);
    foreach (s[i]) uart_send(s[i]);
    uart_send(8'h0D);
  endtask

  // ---------------- checks ----------------
  // Wait until LCD row 2 shows text that starts with want (rows written earlier are skipped)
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

  task automatic finish();
    errors += u_lcd.errors;
    $display("LCD model: %0d commands, %0d data writes, %0d timing/protocol errors",
             u_lcd.n_cmd, u_lcd.n_data, u_lcd.errors);
    if (ledr[1] !== sw[7]) begin
      $display("CHECK ERROR: LEDR[1] (loopback LED) = %b, SW[7] = %b", ledr[1], sw[7]);
      errors++;
    end
    if (errors == 0) $display("TEST PASSED");
    else             $display("TEST FAILED");
    $finish;
  endtask

  initial begin
    if (!$value$plusargs("LB=%d", lb)) lb = 0;
    sw[7] = (lb != 0);
    $display("program %s, SW[7] (loopback) = %0d", `PROG_PREFIX, lb);

    // Self-test at reset runs on the UART only; the LCD then shows the summary
    expect_row(lb ? "PASS 4/4 ALL" : "PASS 2/2 SW7=LB", 300);

    // UART from the PC: typed text appears on LCD row 2 (only without loopback)
    if (!lb) begin
      uart_send("H");
      uart_send("i");
      expect_row("Hi", 20);

      // Instruction mode: the typed instruction is encoded, written to SRAM and run by the core
      uart_send_line("c");
      expect_row("type on the PC", 50);
      uart_send_line("12 * 5");
      expect_row("= 60", 50);
      uart_send_line("-7 * 3");
      expect_row("= -21", 50);
      uart_send_line("0xF0 ^ 0xFF");
      expect_row("= 0x0000000F", 50);
      uart_send_line("100 / 0");                      // RISC-V: no trap, all ones
      expect_row("= -1", 50);
      sw[2] = 1'b1;                                   // SW3..SW1 = 010 -> and
      expect_row("and", 50);
      uart_send_line("12 10");
      expect_row("= 0x00000008", 50);
      sw[2] = 1'b0;
      expect_row("add", 50);
      uart_send_line("sw 0x10005008 1");              // outside the scratch area: refused
      uart_send_line("lw 0x10005008");                // GPIO_IN over AXI4-Lite -> APB
      expect_row("= 0x00000000", 50);
      uart_send_line("lw 0x20000000");                // no slave there: DECERR -> load access fault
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
      uart_send_line("csrrw mstatus 0");             // refused: the firmware needs mstatus
      uart_send_line("ecall");
      expect_row("trap mcause 11", 50);
      uart_send_line("fence");
      expect_row("done", 50);
      uart_send_line("q");
      expect_row("PASS 2/2 SW7=LB", 20);
    end

    // GPIO edge -> IRQ controller -> machine external interrupt
    #(1ms);
    sw[3] = 1'b1;
    expect_row("SW3 up, GPIO IRQ", 20);

    // SW[0] rising edge runs the self-test again, every step on the LCD
    sw[0] = 1'b1;
    if (lb) begin
      expect_row("UART  LB PASS", 50);
      expect_row("SPI   LB PASS", 50);
    end else begin
      expect_row("UART  TX only", 50);
      expect_row("SPI   no SD card", 50);
    end
    expect_row("I2C   EE PASS", 50);
    expect_row("TIMER PASS", 50);
    expect_row(lb ? "PASS 4/4 ALL" : "PASS 2/2 SW7=LB", 50);

    finish();
  end

  initial begin
    #(600ms);
    $display("ERROR: global timeout");
    errors++;
    finish();
  end

  wire unused = &{1'b0, ledg, sd_clk, sd_cmd, sd_dat[3], lcd_blon};

endmodule
