`timescale 1ns/1ps
// DE2-115 board top for the RISC-V SoC (pin map and switches: see README.md)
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
  output wire        HDR_I2C_SCL,
  inout  wire        HDR_I2C_SDA,
  output wire        HDR_SPI_SCK,
  input  wire        HDR_SPI_SO,
  output wire        HDR_SPI_CS_N,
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

  parameter INIT_FILE_B0 = "../../sw/build/de2_demo.b0.hex";
  parameter INIT_FILE_B1 = "../../sw/build/de2_demo.b1.hex";
  parameter INIT_FILE_B2 = "../../sw/build/de2_demo.b2.hex";
  parameter INIT_FILE_B3 = "../../sw/build/de2_demo.b3.hex";

  reg [7:0] por_cnt = 8'd0;
  wire      por_done = &por_cnt;

  always @(posedge CLOCK_50) begin
    if (!por_done) por_cnt <= por_cnt + 8'd1;
  end

  wire rst_n = KEY[0] & por_done;

  reg  [1:0] lb_sync = 2'b00;
  always @(posedge CLOCK_50) lb_sync <= {lb_sync[0], SW[7]};
  wire loopback = lb_sync[1];

  wire       uart_tx;
  wire       spi_sclk, spi_mosi, spi_cs_n;
  wire       scl_o, scl_oe, sda_o, sda_oe;
  wire [7:0] gpio_o, gpio_oe;

  wire uart_rx  = loopback ? uart_tx  : (UART_RXD & EX_UART_RXD);
  wire spi_miso = loopback ? spi_mosi : HDR_SPI_SO;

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
    .i2c_scl_i    (HDR_I2C_SCL),
    .i2c_sda_o    (sda_o),
    .i2c_sda_oe_o (sda_oe),
    .i2c_sda_i    (HDR_I2C_SDA),
    .gpio_o       (gpio_o),
    .gpio_oe_o    (gpio_oe),
    .gpio_i       ({SW[7], ~KEY[1], SW[5:0]})
  );

  assign UART_TXD    = uart_tx;
  assign EX_UART_TXD = uart_tx;

  assign HDR_I2C_SDA  = sda_oe ? sda_o : 1'bz;
  assign HDR_I2C_SCL  = scl_oe ? scl_o : 1'b1;
  assign EEP_I2C_SDAT = 1'bz;
  assign EEP_I2C_SCLK = 1'b1;

  assign HDR_SPI_SCK  = spi_sclk;
  assign HDR_SPI_CS_N = spi_cs_n | loopback;

  assign SD_CLK    = 1'b0;
  assign SD_CMD    = 1'bz;
  assign SD_DAT[3] = 1'b1;
  assign SD_DAT[2] = 1'bz;
  assign SD_DAT[1] = 1'bz;
  assign SD_DAT[0] = 1'bz;

  wire [7:0] gpio_q = gpio_o & gpio_oe;
  assign LCD_DATA = {gpio_q[3:0], 4'b0000};
  assign LCD_RS   = gpio_q[4];
  assign LCD_EN   = gpio_q[5];
  assign LCD_RW   = 1'b0;
  assign LCD_ON   = 1'b1;
  assign LCD_BLON = 1'b0;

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
