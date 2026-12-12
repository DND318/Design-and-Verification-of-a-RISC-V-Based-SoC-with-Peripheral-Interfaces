# RISC-V SoC on the Terasic DE2-115

Quartus project for the Cyclone IV E (EP4CE115F29C7) on the DE2-115 board.
The SoC runs from `CLOCK_50` (50 MHz), so the register defaults
(UART 115200 baud, I2C 100 kHz) are correct without changes.
Only the board wrapper `de2_115_top.v` is FPGA specific; the RTL in `rtl/` is
the same code that passes `make vplan` (217/217).

## Board connections

| SoC signal | Board | Notes |
|---|---|---|
| clock | `CLOCK_50` (PIN_Y2) | 50 MHz |
| reset | `KEY[0]` | pressed = reset; a power-on reset also runs after configuration |
| UART TX / RX | `UART_TXD` / `UART_RXD` (DB9, RS-232) | 115200 8N1, no flow control |
| UART TX / RX (copy) | `EX_UART_TXD` / `EX_UART_RXD` = `GPIO[1]` / `GPIO[0]` on JP5 | for a 3.3 V USB-TTL cable (FT232, CP2102, CH340) |
| I2C SCL / SDA | `EEP_I2C_SCLK` / `EEP_I2C_SDAT` | on-board 24LC32A EEPROM, address 0x50 |
| SPI SCLK / MOSI / MISO / CS_N | `SD_CLK` / `SD_CMD` / `SD_DAT[0]` / `SD_DAT[3]` | SD card slot in SPI mode |
| GPIO out [3:0] | `LCD_DATA[7:4]` | character LCD, 4-bit mode (`LCD_DATA[3:0]` = 0) |
| GPIO out [4] / [5] | `LCD_RS` / `LCD_EN` | `LCD_RW` = 0 (write only), `LCD_ON` = 1 |
| GPIO out [7:6] | `LEDG[7:6]` | LEDG7 blinks at 1 Hz (timer IRQ), LEDG6 on during the self-test |
| GPIO in [7:0] | `SW[7:0]` | slide switches |
| loopback mode | `SW[7]` | 1 = UART TX -> RX and SPI MOSI -> MISO inside `de2_115_top.v` |
| heartbeat | `LEDR[0]` | blinks while the clock runs |
| loopback active | `LEDR[1]` | on when `SW[7]` = 1 |
| reset active | `LEDR[17]` | on while the SoC is held in reset |

SDA is open drain. SCL is driven push-pull: the SoC has one I2C master and
the EEPROM never stretches the clock (spec section on I2C).

The loopback mode lets every peripheral be tested on the board alone, without
an RS-232 cable or an SD card. In loopback mode the SD card chip select is
held high, and `UART_TXD` still sends everything to the DB9 port.

## Build and program (Quartus Prime Lite, WSL + Windows)

1. Build the firmware image (in WSL, from the repo root):

   ```
   make -C sw PROG=de2_demo
   ```

   This writes `sw/build/de2_demo.b0.hex` .. `b3.hex`, one file per SRAM byte
   lane. The RTL loads them with `$readmemh` into block RAM, so the program is
   inside the `.sof` file. After changing the firmware, rebuild it and run the
   Quartus compile again.

2. Open `FPGA/de2_115/de2_115.qpf` in Quartus and run
   Processing > Start Compilation. Quartus resolves the `.hex` paths relative
   to this folder. Quartus on Windows cannot open a project inside the WSL
   file system (`\\wsl.localhost\...`), so keep this clone on a Windows drive
   (for example `F:\thesis_fpga`, which is `/mnt/f/thesis_fpga` in WSL).
   Warning 127007 ("contains don't care values -- overwriting them with 0s")
   is expected: the firmware fills only the start of the 16 KB SRAM.

3. Check timing: in the Compilation Report, open Timing Analyzer >
   Slow 1200mV 85C Model > Setup Summary. The slack for `CLOCK_50` must be
   positive (first build: +2.913 ns, about 58 MHz Fmax).

4. Program for a quick test (lost at power off): Tools > Programmer,
   Hardware Setup = USB-Blaster, mode JTAG, add `output_files/de2_115.sof`,
   Start. The SW19 switch on the board must be in RUN mode.

## Store the design in the configuration flash (EPCS64)

The DE2-115 loads its configuration from the on-board EPCS64 flash at power
on. The `.sof` holds the firmware too (step 1), so after this the board runs
the program by itself, without a PC.

1. File > Convert Programming Files:
   - Programming file type: JTAG Indirect Configuration File (.jic)
   - Configuration device: EPCS64, Mode: Active Serial
   - File name: `output_files/de2_115.jic`
   - Input files to convert: select Flash Loader > Add Device > Cyclone IV E >
     EP4CE115; select SOF Data > Add File > `output_files/de2_115.sof`
   - Generate.
2. Tools > Programmer, mode JTAG, Delete the `.sof` line, Add File
   `output_files/de2_115.jic`, tick Program/Configure, Start. SW19 stays in RUN.
3. Turn the board off and on: the demo starts on its own.

Rebuild the `.jic` (steps 1 and 2) after every firmware or RTL change.

## Using the demo

At reset the firmware runs a self-test and prints it on the UART; the LCD
then shows `RISC-V SoC 0000s` (seconds since reset) and the summary.

| Test | How | LCD row 2 |
|---|---|---|
| UART | `SW[7]` = 1: 8 bytes sent and read back | `UART  LB PASS` (`TX only` when `SW[7]` = 0) |
| SPI | `SW[7]` = 1: 8 bytes loopback at 5 MHz; `SW[7]` = 0: SD card CMD0/CMD8 | `SPI   LB PASS`, `SPI   SD PASS` or `SPI   no SD card` |
| I2C | write and read back 4 bytes at EEPROM address 0x0FF0 | `I2C   EE PASS` |
| Timer + interrupt | count the 10 Hz timer interrupts during 500 ms | `TIMER PASS 5 irq` |
| summary | passed / run, failing tests by letter (U S I T) | `PASS 4/4 ALL` or `PASS 2/2 SW7=LB` |
| GPIO in + IRQ controller | move `SW1`..`SW6` up | `SW3 up, GPIO IRQ` |
| GPIO out | the LCD itself, LEDG7 blinking | |

- Move `SW[0]` up to run the self-test again; this time each step stays on
  the LCD for 0.7 s. Set `SW[7]` first to include UART and SPI.
- With a cable (see below) and `SW[7]` = 0, open a terminal
  (PuTTY, Tera Term) at 115200 8N1: text typed on the PC is echoed and shows
  on LCD row 2; `?` prints help, `!` runs the self-test, `@` prints the
  timer tick count.
- The EEPROM test writes 4 bytes at address 0x0FF0 (last page) on each run.

## Connecting a PC

Either cable works; the two receive lines are combined, and TX goes to both.

- USB-to-RS-232 cable with a DB9 plug: into the board's DB9 port.
- USB-TTL module (FT232, CP2102, CH340): set its voltage jumper to **3.3 V**,
  and do **not** plug it into the DB9 port (RS-232 levels can damage it).
  Wire it to the 40-pin expansion header JP5 (JP6 at its default 3.3 V,
  pins 7-8 shorted):

  | USB-TTL pin | JP5 pin | FPGA |
  |---|---|---|
  | TXD | 1 (`GPIO[0]`) | `EX_UART_RXD`, PIN_AB22 |
  | RXD | 2 (`GPIO[1]`) | `EX_UART_TXD`, PIN_AC15 |
  | GND | 12 (GND) | |
  | VCC | not connected | |

  Pin 1 is marked on the board (square pad / arrow); check it against
  Figure 4-15 of the DE2-115 user manual before wiring. In Windows the
  module appears as a COM port in Device Manager; use that port in PuTTY.

## Board-level simulation

`sim/run.sh` simulates `de2_115_top` with the same firmware built with
`-DSIM` (short pauses, 1 kHz tick; LCD timing unchanged), an HD44780 LCD
model with datasheet timing checks, the 24LC32A EEPROM model, an SD slot
without a card, a UART terminal on the JP5 header pins and the switches:

```
FPGA/de2_115/sim/run.sh          # both SW[7] = 0 and SW[7] = 1
FPGA/de2_115/sim/run.sh 1        # loopback only
```

Each run ends with `TEST PASSED` or `TEST FAILED`; logs are in
`FPGA/de2_115/sim/build/`.

## Files

| File | Purpose |
|---|---|
| `de2_115_top.v` | board wrapper: power-on reset, loopback muxes, tri-state pins, LCD, LEDs |
| `de2_115.qpf`, `de2_115.qsf` | Quartus project, RTL file list, pin assignments |
| `de2_115.sdc` | 50 MHz clock constraint |
| `sim/run.sh` | build firmware with `-DSIM`, build and run the board simulation |
| `sim/tb_de2_115_top.sv` | board-level testbench (UART terminal, switches, checks on the LCD text) |
| `sim/lcd_hd44780_model.sv` | HD44780 LCD model (4-bit writes, busy time and EN pulse checks) |

Quartus output (`db/`, `incremental_db/`, `output_files/`) and
`sim/build/` are ignored by git.
