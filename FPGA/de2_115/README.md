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
| SPI | `SW[7]` = 1: 8 bytes loopback at 5 MHz; `SW[7]` = 0: read the MAX6675 | `SPI   LB PASS`, `SPI   TC 26.25C`, `SPI   TC open` or `SPI   no MAX6675` |
| I2C | write and read back 4 bytes at address 0x0FF0 of the AT24C32 on the Tiny RTC module | `I2C   EE PASS` (`I2C   no EEPROM` = skipped) |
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

### Instruction mode (key `c`, needs `SW[7]` = 0)

Type one RV32IM instruction with its operand values. The firmware encodes
it into a 32-bit machine word, writes it into a code buffer in SRAM and the
core executes it (one bus port for code and data, no cache). Operands:
`rs1` = `a0`, `rs2` = `a1`, `rd` = `a2`. The terminal shows the machine
code, the result and the cycle count (read from `mcycle` around the
instruction); the LCD shows `<insn> <machine code>` and the result.
`q` leaves the mode, `?` prints help.

| Typed | Machine code | Result (board simulation) |
|---|---|---|
| `12 * 5` or `mul 12 5` | `0x02B50633` | `60`, 7 cycles |
| `100 / 0` | `0x02B54633` | `-1` (RISC-V: no trap on divide by zero) |
| `addi 5 -3` | `0xFFD50613` | `2`, 6 cycles |
| `srai -16 2` | `0x40255613` | `0xFFFFFFFC` |
| `lui 0x12345` | `0x12345637` | `0x12345000` |
| `beq 7 7`, `bne 7 7` | `0x00B50863`, `0x00B51863` | `taken`, `not taken`, 5 cycles |
| `jal` | `0x0080066F` | link = pc + 4 |
| `csrrw mscratch 0x55`, `csrr mscratch` | `0x34051673`, `0x34002673` | `0x55` |
| `lw 0x10005008` | `0x00052603` | `GPIO_IN` over AXI4-Lite and APB, 11 cycles |
| `lw 0x20000000` | | DECERR -> trap, mcause 5 |
| `sb <scratch> 0x80`, `lb`, `lbu` | | `-128`, `128` (sign / zero extension) |
| `ecall` | `0x00000073` | trap, mcause 11 |
| `12 10` | | operation from `SW3..SW1`: 000 add, 001 sub, 010 and, 011 or, 100 xor, 101 mul, 110 div, 111 rem |

All RV32IM instructions are accepted: R-type and M, I-type ALU and shifts,
`lui auipc`, loads and stores, the six branches, `jal jalr`, the six CSR
instructions, `ecall ebreak fence`. `mret` and `wfi` are not run (they would
change where the firmware runs). Stores go only into a 16-word scratch area
(address printed by `?`), and only `mscratch` may be written; the other CSRs
can be read with `csrr <csr>`. Compared with the CPI table of the spec
(0-wait memory), each SRAM access over the AXI bus adds one cycle: +1 for
most instructions (fetch), +2 for loads and stores (fetch and data).


## Extension modules on header JP5 (I2C and SPI)

The I2C and SPI pins of the SoC go to the 40-pin header JP5. The on-board
24LC32A EEPROM and the SD card slot are no longer used.

| JP5 pin | FPGA pin | Signal | Goes to |
|---|---|---|---|
| 3 | AB21 (GPIO[2]) | `HDR_I2C_SCL` | OLED SCL, Tiny RTC SCL (through level shifter) |
| 4 | Y17 (GPIO[3]) | `HDR_I2C_SDA` | OLED SDA, Tiny RTC SDA (through level shifter) |
| 5 | AC21 (GPIO[4]) | `HDR_SPI_SCK` | MAX6675 SCK |
| 6 | Y16 (GPIO[5]) | `HDR_SPI_SO` | MAX6675 SO |
| 7 | AD21 (GPIO[6]) | `HDR_SPI_CS_N` | MAX6675 CS |
| 11 | | 5 V | Tiny RTC VCC, level shifter HV |
| 29 | | 3.3 V | OLED VCC, MAX6675 VCC, level shifter LV, 10k pull-ups |
| 12, 30 | | GND | all modules |

- OLED NFP1315-61A (SSD1306, 128x64, address 0x3C) and MAX6675 run at 3.3 V
  and connect directly.
- The Tiny RTC (DS1307 at 0x68, AT24C32 at 0x50) needs 5 V and has 5 V
  pull-ups on SDA/SCL, so it connects through a level shifter (a 4-channel
  BSS138 module, or two 2N7000 with 10k pull-ups to 3.3 V on the FPGA side).
  Never wire the 5 V pull-ups straight to the FPGA.
- `KEY[1]` is read on `gpio_i[6]` (it replaces `SW[6]`).

What the firmware does with them:

- Status screen (OLED and LCD row 1) every second: time and date from the
  DS1307, temperature from the MAX6675 (`TC open` when the thermocouple is
  not plugged in), self-test summary. Missing modules show `no RTC` / `no TC`.
- `KEY1` (or key `a` on the terminal) runs a stored list of 14 instructions
  one by one through instruction mode (`addi`, `add`, `sub`, `mul`, `div`,
  `rem`, `slli`, `lui`, `beq`, `sw`, `lw`, GPIO read, divide by zero, bus
  error trap). Each step shows on the OLED and LCD for 1.4 s. `KEY1` again
  stops it.
- Key `t` on the terminal sets the clock: type `hhmmss ddmmyy` and Enter.
- Key `p` on the terminal: type your own list for `KEY1` (up to 10
  instructions, 17 characters each, same syntax as instruction mode, `S` =
  scratch address), one per line; an empty line ends it. `p` followed by an
  empty line goes back to the built-in list. The list is kept in SRAM until
  reset.
- At power-up a DS1307 with its clock halted is started at 00:00:00 01/01/26.

The board simulation (`sim/run.sh`) has models of the DS1307, SSD1306 and
MAX6675 and checks all of the above; it also writes the OLED picture to
`sim/build/oled_*.pbm`.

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
