# AMBA protocol assertions (SVA)

Checkers in `sva/`, attached with `bind`, so neither the RTL nor the testbenches change.
Every failure prints one line `SVA: [<spec section>] <message> (<instance>)`; `scripts/check_log.sh`
fails the test on any such line. At the end of a run every checker prints one `SVA-STAT` line
(handshakes and stall cycles per channel), which shows whether a rule was actually exercised.

Spec references: AXI = ARM IHI 0022 (AMBA AXI and ACE Protocol Specification, AXI4-Lite in Part B1),
APB = ARM IHI 0024 (AMBA APB Protocol Specification, APB4). REC = recommendation, not a spec rule.

## Checkers and where they are bound

| Checker | File | Bound to (bind file) | Instances in tb_bus / tb_soc_top |
|---|---|---|---|
| `axi_lite_sva` | sva/axi_lite_sva.sv | AXI master port of `axi_lite_master`, slave ports of `axi_lite_xbar_1x2`, `axi_lite_sram`, `axi_lite_to_apb` (sva/bus_bind.sv) | 5 / 4 |
| `apb_master_sva` | sva/apb_master_sva.sv | APB side of `axi_lite_to_apb` (sva/bus_bind.sv) | 1 / 1 |
| `apb_slave_sva` | sva/apb_slave_sva.sv | `uart_apb`, `spi_apb`, `i2c_apb`, `timer_apb`, `irqc_apb`, `gpio_apb` (sva/<blk>_bind.sv) | - / 6 |

## AXI4-Lite rules (`axi_lite_sva`, 29 assertions)

ERRM = rule for the master side of the link, ERRS = rule for the slave side.

| Assertion | Spec | Rule | vplan |
|---|---|---|---|
| ERRM_AWVALID_RESET, ERRM_WVALID_RESET, ERRM_ARVALID_RESET | AXI A3.1.2 | master VALID Low while ARESETn is Low | - |
| ERRS_BVALID_RESET, ERRS_RVALID_RESET | AXI A3.1.2 | slave VALID Low while ARESETn is Low | - |
| ERRM_VALID_X, ERRS_VALID_X | AXI A3.2.1 | VALID/READY never X or Z out of reset | - |
| ERRM_AWVALID_STABLE, ERRM_WVALID_STABLE, ERRM_ARVALID_STABLE | AXI A3.2.1 | once VALID is High it stays High until READY | BUS-14 |
| ERRS_BVALID_STABLE, ERRS_RVALID_STABLE | AXI A3.2.1 | same for the response channels | BUS-14 |
| ERRM_AW_STABLE, ERRM_W_STABLE, ERRM_AR_STABLE | AXI A3.2.1 | address/data/strobes/prot stable while VALID and not READY | BUS-14 |
| ERRS_B_STABLE, ERRS_R_STABLE | AXI A3.2.1 | BRESP, RDATA/RRESP stable while VALID and not READY | BUS-14 |
| ERRM_AW_X, ERRM_W_X, ERRM_AR_X, ERRS_B_X, ERRS_R_X | AXI A3.2.1 | control signals known while VALID | - |
| ERRS_BVALID_AFTER_AW, ERRS_BVALID_AFTER_W | AXI A3.3.1 | write response only after both the AW and the W handshake | BUS-14 |
| ERRS_RVALID_AFTER_AR | AXI A3.3.1 | read data only after the AR handshake | BUS-07 |
| ERRS_BRESP_EXOKAY, ERRS_RRESP_EXOKAY | AXI B1.1 | AXI4-Lite has no exclusive access: EXOKAY never used | BUS-15 |
| RECS_MAX_WAIT, RECM_MAX_WAIT | REC | READY within MAX_WAIT (1000) cycles | - |

## APB4 rules, slave port (`apb_slave_sva`, 12 assertions)

| Assertion | Spec | Rule | vplan |
|---|---|---|---|
| a_idle_in_reset | APB 4.1 | PSEL and PENABLE Low in reset | - |
| a_setup_then_access | APB 4.1 | SETUP lasts one cycle and is followed by ACCESS | BUS-09, <BLK> timing-check items |
| a_first_cycle_setup | APB 4.1 | PENABLE Low in the first PSEL cycle | BUS-09 |
| a_hold_until_ready | APB 3.1.2 | stay in ACCESS until PREADY | BUS-11 |
| a_penable_low_after | APB 4.1 | PENABLE Low after the transfer | BUS-09 |
| a_stable_in_access | APB 3.1 | PADDR, PWRITE, PWDATA, PSTRB stable from SETUP to the end of ACCESS | BUS-09 |
| a_read_no_strb | APB 3.2 | PSTRB all zero on a read | BUS-10 |
| a_ctrl_known, a_pready_known | APB 2 | control and PREADY/PSLVERR known while selected | - |
| a_prdata_known | APB 3.3 | PRDATA known in the last read ACCESS cycle | - |
| a_pslverr_in_access | APB 3.4 | PSLVERR only in the last ACCESS cycle | BUS-12 |
| a_max_wait | REC | PREADY within MAX_WAIT (64) cycles | - |

PENABLE is shared by all slaves, so "PENABLE only with PSEL" is checked once on the bridge side
(`m_penable_with_psel`), not per slave.

## APB4 rules, bridge master side (`apb_master_sva`, 12 assertions)

| Assertion | Spec | Rule | vplan |
|---|---|---|---|
| m_idle_in_reset | APB 4.1 | no PSELx in reset | - |
| m_psel_onehot | APB 2 | at most one PSELx High | BUS-04 |
| m_psel_enabled | design | no PSEL for a disabled slot (SLOT_EN) | BUS-05 |
| m_setup_then_access | APB 4.1 | SETUP followed by ACCESS of the same slave | BUS-09 |
| m_first_cycle_setup | APB 4.1 | PENABLE Low in the first PSEL cycle | BUS-09 |
| m_penable_with_psel | APB 4.1 | PENABLE only while a PSELx is High | BUS-09 |
| m_hold_until_ready | APB 3.1.2 | stay in ACCESS of the same slave until PREADY | BUS-11 |
| m_penable_low_after | APB 4.1 | PENABLE Low after the transfer | BUS-09 |
| m_stable_in_access | APB 3.1 | PADDR, PWRITE, PWDATA, PSTRB, PPROT stable in ACCESS | BUS-09, BUS-10 |
| m_read_no_strb | APB 3.2 | PSTRB all zero on a read | BUS-10 |
| m_ctrl_known | APB 2 | control known while selected | - |
| m_max_wait | REC | PREADY within MAX_WAIT (64) cycles | - |

## Deliberate protocol violations in the testbench

`uart_reg_test`, `uart_rx_test`, `spi_reg_test` and `spi_fifo_test` send a SETUP without ACCESS on
purpose (the DUT must ignore it). The APB VIP raises `amba_sva_pkg::apb_inject` for that transfer,
and `a_setup_then_access` / `a_read_no_strb` are disabled while it is set. All other rules stay on.
