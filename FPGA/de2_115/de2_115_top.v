`timescale 1ns/1ps
// DE2-115 board top for the RISC-V SoC (pin map and switches: see README.md).
//   GPIO out[3:0] -> LCD_DATA[7:4] (4-bit mode), out[4] -> LCD_RS,
//   out[5] -> LCD_EN, out[7:6] -> LEDG[7:6]; GPIO in[7:0] <- SW[7:0].
//   SW[7] = 1: loopback test mode, UART TX -> RX and SPI MOSI -> MISO inside
//   this file (no cable or SD card needed); the firmware reads SW[7] too.
//   UART also on expansion header JP5 for a 3.3 V USB-TTL cable (FT232):
//   EX_UART_RXD = GPIO[0] (pin 1), EX_UART_TXD = GPIO[1] (pin 2), GND = pin 12.
module de2_115_top (
  input  wire        CLOCK_50,
  input  wire [3:0]  KEY,
  input  wire [17:0] SW,
  output wire [17:0] LEDR,
  output wire [8:0]  LEDG,
  input  wire        UART_RXD,
  output wire        UART_TXD,
  input  wire        EX_UART_RXD,
  output wire        EX_UART_TXD,
  output wire        EEP_I2C_SCLK,
  inout  wire        EEP_I2C_SDAT,
  output wire        SD_CLK,
  inout  wire        SD_CMD,
  inout  wire [3:0]  SD_DAT,
  output wire [7:0]  LCD_DATA,
  output wire        LCD_EN,
  output wire        LCD_RW,
  output wire        LCD_RS,
  output wire        LCD_ON,
  output wire        LCD_BLON
);

  // Paths are relative to this Quartus project directory
  parameter INIT_FILE_B0 = "../../sw/build/de2_demo.b0.hex";
  parameter INIT_FILE_B1 = "../../sw/build/de2_demo.b1.hex";
  parameter INIT_FILE_B2 = "../../sw/build/de2_demo.b2.hex";
  parameter INIT_FILE_B3 = "../../sw/build/de2_demo.b3.hex";

  // ---------------- reset ----------------
  // Power-on reset: registers power up as 0 after configuration
  reg [7:0] por_cnt = 8'd0;
  wire      por_done = &por_cnt;

  always @(posedge CLOCK_50) begin
    if (!por_done) por_cnt <= por_cnt + 8'd1;
  end

  wire rst_n = KEY[0] & por_done;

  // ---------------- loopback switch ----------------
  // SW[7] goes through two flip-flops before it steers the muxes
  reg  [1:0] lb_sync = 2'b00;
  always @(posedge CLOCK_50) lb_sync <= {lb_sync[0], SW[7]};
  wire loopback = lb_sync[1];

  // ---------------- SoC ----------------
  wire       uart_tx;
  wire       spi_sclk, spi_mosi, spi_cs_n;
  wire       scl_o, scl_oe, sda_o, sda_oe;
  wire [7:0] gpio_o, gpio_oe;

  // RS-232 and header receivers idle high (header pin has a weak pull-up), so
  // either cable works without a switch
  wire uart_rx  = loopback ? uart_tx  : (UART_RXD & EX_UART_RXD);
  wire spi_miso = loopback ? spi_mosi : SD_DAT[0];

  soc_top #(
    .INIT_FILE_B0 (INIT_FILE_B0),
    .INIT_FILE_B1 (INIT_FILE_B1),
    .INIT_FILE_B2 (INIT_FILE_B2),
    .INIT_FILE_B3 (INIT_FILE_B3)
  ) u_soc (
    .clk_i        (CLOCK_50),
    .rst_ni       (rst_n),
    .uart_tx_o    (uart_tx),
    .uart_rx_i    (uart_rx),
    .spi_sclk_o   (spi_sclk),
    .spi_mosi_o   (spi_mosi),
    .spi_miso_i   (spi_miso),
    .spi_cs_no    (spi_cs_n),
    .i2c_scl_o    (scl_o),
    .i2c_scl_oe_o (scl_oe),
    .i2c_scl_i    (EEP_I2C_SCLK),
    .i2c_sda_o    (sda_o),
    .i2c_sda_oe_o (sda_oe),
    .i2c_sda_i    (EEP_I2C_SDAT),
    .gpio_o       (gpio_o),
    .gpio_oe_o    (gpio_oe),
    .gpio_i       (SW[7:0])
  );

  // ---------------- pins ----------------
  assign UART_TXD    = uart_tx;
  assign EX_UART_TXD = uart_tx;

  // I2C: SDA open drain; SCL driven push-pull (single master, the EEPROM
  // never stretches the clock): Low when scl_oe = 1, High otherwise.
  assign EEP_I2C_SDAT = sda_oe ? sda_o : 1'bz;
  assign EEP_I2C_SCLK = scl_oe ? scl_o : 1'b1;

  // SD card in SPI mode (CS held high in loopback mode)
  assign SD_CLK    = spi_sclk;
  assign SD_CMD    = spi_mosi;
  assign SD_DAT[3] = spi_cs_n | loopback;
  assign SD_DAT[2] = 1'bz;
  assign SD_DAT[1] = 1'bz;
  assign SD_DAT[0] = 1'bz;

  // Character LCD (HD44780) in 4-bit mode, write only
  wire [7:0] gpio_q = gpio_o & gpio_oe;
  assign LCD_DATA = {gpio_q[3:0], 4'b0000};
  assign LCD_RS   = gpio_q[4];
  assign LCD_EN   = gpio_q[5];
  assign LCD_RW   = 1'b0;
  assign LCD_ON   = 1'b1;
  assign LCD_BLON = 1'b0;     // the DE2-115 LCD module has no backlight

  // LEDs
  reg [24:0] beat_q = 25'd0;
  always @(posedge CLOCK_50) beat_q <= beat_q + 25'd1;

  assign LEDG[5:0]   = 6'd0;
  assign LEDG[7:6]   = gpio_q[7:6];
  assign LEDG[8]     = 1'b0;
  assign LEDR[0]     = beat_q[24];
  assign LEDR[1]     = loopback;
  assign LEDR[16:2]  = 15'd0;
  assign LEDR[17]    = !rst_n;

endmodule
