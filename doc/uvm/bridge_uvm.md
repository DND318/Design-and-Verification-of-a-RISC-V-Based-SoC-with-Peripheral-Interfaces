# UVM testbench of the AXI4-Lite-to-APB bridge

Run (XSim): `make uvm TOP=bridge TEST=<test> [SEED=n]`, `make regress TOP=bridge [SEEDS=n]`,
coverage `make cov TOPS=bridge`, bug injection `make mutants MFLOW=uvm`.

## Structure

| Part | File | Role |
|---|---|---|
| AXI4-Lite master agent | vip/axil_vip/ | Driver: write and read threads run in parallel (one outstanding each), random AW/W skew, random BREADY/RREADY delay or early READY, payload scrambled after each handshake. Monitor: pairs AW+W with B and AR with R, checks B/R stability while READY is Low. |
| APB slave agent | vip/apbs_vip/ | Responder: model of the 16 slots with memory, random wait states (`min_wait..max_wait`), random PSLVERR (`err_pct`), random noise on idle slots and during wait states; checks SETUP before ACCESS and PSEL/PADDR/PWRITE held in ACCESS. Monitor: one item per finished transfer, PSEL one-hot. |
| Scoreboard | tb/uvm/bridge_scoreboard.sv | Each AXI transfer to an enabled slot = next APB transfer (slot, PADDR, PWRITE, PWDATA, PSTRB, PPROT); PSTRB = 0 on reads; RDATA = PRDATA; RESP = SLVERR iff PSLVERR. Disabled slot (SLOT_EN = 0x003F): SLVERR and no APB transfer. Write has priority over a read in the same cycle. End-to-end: read data = last data written (byte strobes). |
| Coverage | tb/uvm/bridge_coverage.sv | cg_axi: kind x response, kind x slot, strobes, READY wait, address wait, AW/W skew, read/write collision. cg_apb: write x wait states x PSLVERR, PPROT. |
| SVA | sva/bridge_bind.sv | axi_lite_sva (AXI side) and apb_master_sva (APB side) bound to the DUT. |

## Tests

| Test | APB wait | PSLVERR | READY delay | Disabled slots | Items |
|---|---|---|---|---|---|
| bridge_smoke_test | 0 | 0 % | none | 1 | 26 (directed, in order) |
| bridge_rand_test | 0..4 | 10 % | 0..3, 50 % early | 10 % | 500 |
| bridge_stress_test | 0..15 | 20 % | 0..8, 20 % early | 10 % | 300 |
| bridge_err_test | 0..2 | 50 % | 0..2, 50 % early | 40 % | 200 |

## Bug injection (bridge mutants)

Clean RTL: 4/4 tests pass, 0 assertion failures. With each mutant of axi_lite_to_apb.v:

| ID | Mutation | Class TB (bus) | SVA in bus TB | UVM | SVA in UVM TB |
|---|---|---|---|---|---|
| BUS-B2 | read priority over write | yes | no | yes (scoreboard) | no |
| P01 | PENABLE High in SETUP | yes | yes | yes (responder) | yes |
| P02 | PREADY ignored | yes | yes | yes (responder, scoreboard) | yes |
| P03 | PSTRB not zero on reads | yes | yes | yes (scoreboard) | yes |
| P04 | PWDATA not held | no | no | yes (scoreboard) | yes |
| P05 | BVALID during ACCESS | yes | yes | yes (monitor, scoreboard) | yes |
| P06 | RVALID dropped without RREADY | no | no | yes (monitor, driver) | yes |
| P07 | PSEL0 also High | yes | yes | yes (monitor) | yes |
| P08 | EXOKAY on reads | yes | yes | yes (scoreboard) | yes |

P04 and P06 need READY back-pressure, APB wait states and a master that changes W after the
handshake: the bus class TB does not create them, the UVM agents do. The smoke test alone
misses BUS-B2, P02 and P06 (no collision, no wait state, no delay).
