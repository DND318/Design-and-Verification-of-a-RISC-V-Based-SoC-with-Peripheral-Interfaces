# Bug injection results (make mutants, Verilator 5.020, develop 81b5172 + SVA)

TB = class testbench reports a failure, SVA = at least one AMBA assertion fires.

| ID | Block | Mutation | TB detects | SVA detects | Assertions | Failing tests |
|---|---|---|---|---|---|---|
| UART-B1 | uart | parity uses the wrong CTRL bit | yes | no | - | uart_irq_test, uart_loopback_test, uart_rand_test, uart_tx_test |
| UART-B2 | uart | start bit checked at a quarter bit | yes | no | - | uart_rx_test |
| TIMER-B1 | timer | TCMP reset value 0 instead of all ones | yes | no | - | timer_rand_test, timer_reg_test, timer_reset_test |
| TIMER-B2 | timer | prescaler off by one | yes | no | - | timer_count_test, timer_div_test, timer_rand_test |
| GPIO-B1 | gpio | W1C clears all bits | yes | no | - | gpio_irq_test, gpio_rand_test |
| GPIO-B2 | gpio | falling edge detected as rising | yes | no | - | gpio_input_test, gpio_irq_test, gpio_rand_test, gpio_reset_test |
| SPI-B1 | spi | RX shift direction for LSB first | yes | no | - | spi_fifo_test, spi_mode_test, spi_rand_test, spi_timing_test |
| SPI-B2 | spi | ISR.done on every frame | yes | no | - | spi_fifo_test, spi_irq_test |
| I2C-B1 | i2c | ACK/NACK inverted on read | yes | no | - | i2c_bus_test, i2c_rand_test, i2c_read_test, i2c_write_test |
| IRQC-B1 | irqc | meip ignores IRQ_ENABLE | yes | no | - | irqc_func_test, irqc_prio_test, irqc_rand_test, irqc_reg_test, irqc_reset_test |
| BUS-B1 | bus | SRAM window decoded twice as large | yes | no | - | bus_decode_test, bus_master_test, bus_rand_test |
| BUS-B2 | bus | bridge gives read priority over write | yes | no | - | bus_apb_test |
| P01 | bus | PENABLE already High in SETUP | yes | yes | m_first_cycle_setup, m_penable_low_after, m_stable_in_access | bus_apb_test, bus_decode_test, bus_master_test, bus_rand_test |
| P02 | bus | bridge ignores PREADY (no wait states) | yes | yes | m_hold_until_ready | bus_apb_test, bus_rand_test |
| P03 | bus | PSTRB not zero on reads | yes | yes | m_read_no_strb | bus_apb_test, bus_decode_test, bus_master_test, bus_rand_test |
| P04 | bus | PWDATA taken from the AXI W channel, not held | no | no | - | - |
| P05 | bus | BVALID already during the APB ACCESS | yes | yes | ERRM_ARVALID_STABLE, ERRM_AR_STABLE, ERRM_AWVALID_STABLE, ERRM_AW_STABLE, ERRM_WVALID_STABLE, ERRM_W_STABLE, ERRS_BVALID_AFTER_AW, ERRS_BVALID_AFTER_W, RECM_MAX_WAIT, RECS_MAX_WAIT | bus_apb_test, bus_decode_test, bus_rand_test |
| P06 | bus | RVALID dropped without RREADY | no | no | - | - |
| P07 | bus | PSEL0 also High on every transfer | yes | yes | RECS_MAX_WAIT, m_penable_low_after, m_psel_onehot | bus_apb_test, bus_decode_test, bus_master_test, bus_rand_test |
| P08 | bus | EXOKAY instead of OKAY on reads | yes | yes | ERRS_RRESP_EXOKAY | bus_apb_test, bus_decode_test, bus_master_test, bus_rand_test |
| P09 | bus | SRAM read data not held until RREADY | no | no | - | - |
| P10 | bus | DECERR BVALID before the W handshake | no | no | - | - |
| P11 | bus | AWVALID dropped before AWREADY | yes | yes | ERRM_AWVALID_STABLE | bus_master_test, bus_rand_test |
| P12 | bus | ARVALID dropped before ARREADY | yes | yes | ERRM_ARVALID_STABLE | bus_master_test, bus_rand_test |
| P13 | bus | BREADY only after both handshakes (legal) | no | no | - | - |
