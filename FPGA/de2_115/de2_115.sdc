# Timing constraints for de2_115_top
create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]
derive_clock_uncertainty

set_false_path -from [get_ports {KEY[*] SW[*] UART_RXD EX_UART_RXD EEP_I2C_SDAT EEP_I2C_SCLK SD_DAT[*] SD_CMD HDR_I2C_SDA HDR_SPI_SO}]
set_false_path -to   [get_ports {LEDR[*] LEDG[*] UART_TXD EEP_I2C_SDAT EEP_I2C_SCLK SD_CLK SD_CMD SD_DAT[*] EX_UART_TXD LCD_* HDR_*}]
