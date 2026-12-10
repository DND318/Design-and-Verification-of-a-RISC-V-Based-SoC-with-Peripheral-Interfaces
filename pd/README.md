# Physical design: AXI4-Lite-to-APB bridge on sky130

RTL-to-GDS of `rtl/bus/axi_lite_to_apb.v` with OpenLane 2 (Classic flow) on SkyWater sky130A,
standard cells `sky130_fd_sc_hd`. OpenLane runs inside its Docker image, so only Python + Docker are needed on WSL.

| Item | Value |
|---|---|
| Tool | OpenLane 2.3.10 (`--dockerized`), PDK sky130A via volare (`~/.volare`) |
| Clock | `clk_i`, 20 ns (50 MHz, same as the DE2-115 board) |
| I/O timing | input / output delay 4 ns (20 % of the period), load 33 fF, driver `inv_2` |
| Die | 300 x 300 um, fixed (the block has 767 pins, so the size is set by the pins, not by the cells) |
| Pins | West: AXI4-Lite slave + clk/rst, East: APB master outputs + PREADY/PSLVERR, North/South: PRDATA[511:256] / [255:0] |
| Signoff | Magic + KLayout DRC, Netgen LVS, antenna check, STA in all corners, Magic/KLayout GDS XOR |

## Files

```
pd/
  Makefile                      check | install | smoke | layout | report | png | gui | clean
  axi_lite_to_apb/config.json   OpenLane 2 configuration
  axi_lite_to_apb/constraint.sdc
  axi_lite_to_apb/pin_order.cfg pin side per port
  scripts/check_env.sh          checks RAM, disk, python, docker, openlane
  scripts/report.py             metrics.json -> area / timing / power / DRC / LVS table (report.md)
  scripts/render.py             KLayout batch: GDS -> PNG
```

## Run

```bash
cd pd
make check      # what is missing on this machine
make install    # once: openlane 2.3.10 into ~/ol2-venv
make smoke      # once: pulls the Docker image (~8 GB) and sky130A, runs a tiny test design
make layout     # ~5-15 min; results in axi_lite_to_apb/runs/main/final/
make report     # summary table, saved as runs/main/report.md
make png        # axi_lite_to_apb/axi_lite_to_apb_layout.png
make gui        # interactive KLayout view (WSLg)
```

`runs/` is ignored by git. Main outputs: `final/gds/*.gds`, `final/def/*.def`, `final/nl/*.nl.v`,
`final/spef/`, `final/metrics.json`, and per-step logs and reports in `runs/main/<nn>-<step>/`.
