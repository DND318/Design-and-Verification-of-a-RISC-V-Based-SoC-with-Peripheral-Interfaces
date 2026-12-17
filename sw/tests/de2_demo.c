/* DE2-115 board demo: self-test of every peripheral, results on the LCD and UART.
   Board wiring (FPGA/de2_115/de2_115_top.v):
     GPIO out[3:0] = LCD D7..D4, out[4] = LCD RS, out[5] = LCD EN (4-bit mode),
     out[6] = LEDG[6] (on while the self-test runs), out[7] = LEDG[7] (1 Hz, timer IRQ).
     GPIO in[7:0] = SW[7:0]. SW[7] = 1: loopback mode (UART TX->RX, SPI MOSI->MISO).
   Self-test (at reset: UART only, then summary on the LCD; on SW[0] rising
   edge or key '!': every step on the LCD):
     UART  loopback, 8 bytes sent and compared (needs SW[7] = 1)
     SPI   loopback, 8 bytes; with SW[7] = 0: SD card CMD0/CMD8
     I2C   write/read 4 bytes in the on-board 24LC32A EEPROM (address 0x50)
     TIMER 10 Hz machine timer interrupt, 5 ticks expected in 500 ms
   GPIO + IRQC: SW[6:1] rising edge -> "SWn up" on the LCD and UART.
   UART 115200 8N1 (when SW[7] = 0): echo, typed text shows on LCD line 2;
   keys ? help, ! self-test, @ tick count.
   Only zero-initialised globals are used: .data is not reloaded by KEY[0] reset. */
#include "soc.h"

/* -DSIM (FPGA/de2_115/sim/run.sh): same program with short pauses and a
   faster tick, so a board-level simulation finishes in seconds. LCD timing
   is not changed. */
#ifdef SIM
#define TICK_HZ       1000u
#define PAUSE_MS      2u
#else
#define TICK_HZ       10u
#define PAUSE_MS      700u                  /* time to read each result on the LCD */
#endif
#define TICK_CYCLES   (CLK_HZ / TICK_HZ)

#define GP_LCD_RS     (1u << 4)
#define GP_LCD_EN     (1u << 5)
#define GP_LED_TEST   (1u << 6)
#define GP_LED_BEAT   (1u << 7)
#define SW_LOOPBACK   (1u << 7)

static volatile uint32_t ticks;
static volatile uint32_t sw_events;
static volatile uint32_t last_exc;            /* mcause of the last exception (calculator lw/sw) */
static volatile uint32_t gpio_shadow;      /* last value written to GPIO_OUT */
static uint32_t lcd_ready;                 /* LCD initialised: results also go to row 2 */
static char     summary[17];               /* last self-test summary line */

/* ---------------- 64-bit timer helpers ---------------- */
static uint64_t timer_now(void)
{
    uint32_t hi, lo;
    do {
        hi = TIMER_TDR1;
        lo = TIMER_TDR0;
    } while (hi != TIMER_TDR1);
    return ((uint64_t)hi << 32) | lo;
}

static void timer_set_cmp(uint64_t t)
{
    TIMER_TCMP1 = 0xFFFFFFFFu;              /* avoid a spurious match while updating */
    TIMER_TCMP0 = (uint32_t)t;
    TIMER_TCMP1 = (uint32_t)(t >> 32);
}

static void delay_us(uint32_t us)
{
    uint64_t end = timer_now() + (uint64_t)us * (CLK_HZ / 1000000u);
    while (timer_now() < end)
        ;
}

static void delay_ms(uint32_t ms)
{
    delay_us(ms * 1000u);
}

/* GPIO output bits shared by main (LCD) and the timer IRQ (LED): change them
   with interrupts off so neither side loses the other's bits. */
static void gpio_update(uint32_t clear, uint32_t set)
{
    uint32_t mstatus = csr_read(mstatus);
    csr_clear(mstatus, MSTATUS_MIE);
    gpio_shadow = (gpio_shadow & ~clear) | set;
    GPIO_OUT = gpio_shadow;
    if (mstatus & MSTATUS_MIE)
        csr_set(mstatus, MSTATUS_MIE);
}

/* ---------------- trap handler (called from crt0.S) ---------------- */
uint32_t trap_handler(uint32_t mcause, uint32_t mepc)
{
    if (mcause == MCAUSE_MTI) {
        uint64_t cmp = ((uint64_t)TIMER_TCMP1 << 32) | TIMER_TCMP0;
        timer_set_cmp(cmp + TICK_CYCLES);
        ticks++;
        gpio_shadow = (gpio_shadow & ~GP_LED_BEAT) | (((ticks / (TICK_HZ / 2u)) & 1u) ? GP_LED_BEAT : 0u);
        GPIO_OUT = gpio_shadow;
        return mepc;
    }
    if (mcause == MCAUSE_MEI) {
        if (IRQC_ID == 4) {                 /* GPIO */
            sw_events |= GPIO_IS;
            GPIO_IS = 0xFF;
        }
        return mepc;
    }
    last_exc = mcause;
    uart_puts("\n!! exception mcause=");
    uart_puthex(mcause);
    uart_puts(" mepc=");
    uart_puthex(mepc);
    uart_puts("\n");
    return mepc + 4;
}

/* ---------------- character LCD (HD44780, 4-bit, write only) ---------------- */
static void lcd_nibble(uint32_t rs, uint32_t n)
{
    uint32_t bits = (n & 0xFu) | (rs ? GP_LCD_RS : 0u);
    gpio_update(0x0Fu | GP_LCD_RS | GP_LCD_EN, bits);       /* set RS and data, EN low */
    delay_us(1);
    gpio_update(0, GP_LCD_EN);                               /* EN high >= 450 ns */
    delay_us(1);
    gpio_update(GP_LCD_EN, 0);                               /* falling edge latches */
    delay_us(1);
}

static void lcd_write(uint32_t rs, uint8_t b)
{
    lcd_nibble(rs, b >> 4);
    lcd_nibble(rs, b);
    delay_us(50);                           /* most commands take 37 us */
}

static void lcd_cmd(uint8_t c)
{
    lcd_write(0, c);
    if (c <= 0x03u)
        delay_ms(2);                        /* clear / home take 1.52 ms */
}

static void lcd_init(void)
{
    delay_ms(50);                           /* > 40 ms after power on */
    lcd_nibble(0, 0x3);                     /* 8-bit mode, three times (datasheet Figure 24) */
    delay_ms(5);
    lcd_nibble(0, 0x3);
    delay_us(200);
    lcd_nibble(0, 0x3);
    delay_us(200);
    lcd_nibble(0, 0x2);                     /* now 4-bit mode */
    delay_us(200);
    lcd_cmd(0x28);                          /* 4-bit, 2 lines, 5x8 dots */
    lcd_cmd(0x08);                          /* display off */
    lcd_cmd(0x01);                          /* clear */
    lcd_cmd(0x06);                          /* increment, no shift */
    lcd_cmd(0x0C);                          /* display on, cursor off */
}

/* Write one 16-character line (row 0 or 1), padded with spaces */
__attribute__((noinline)) static void lcd_line(uint32_t row, const char *s)
{
    lcd_cmd(row ? 0xC0 : 0x80);
    for (int i = 0; i < 16; i++)
        lcd_write(1, (uint8_t)(*s ? *s++ : ' '));
}

/* ---------------- small text helpers ---------------- */
static char *str_cpy(char *d, const char *s)
{
    while (*s)
        *d++ = *s++;
    *d = 0;
    return d;
}

static char *str_dec(char *d, uint32_t v, int width)
{
    char tmp[10];
    int n = 0;
    do {
        tmp[n++] = (char)('0' + v % 10);
        v /= 10;
    } while (v && n < 10);
    while (n < width)
        tmp[n++] = '0';
    while (n)
        *d++ = tmp[--n];
    *d = 0;
    return d;
}

static void put_byte(uint8_t b)
{
    const char *hx = "0123456789ABCDEF";
    uart_putc(hx[b >> 4]);
    uart_putc(hx[b & 0xF]);
}

/* Print a result line on the UART and, once the LCD is up, show it on row 2 */
static void report(const char *msg)
{
    if (lcd_ready)
        lcd_line(1, msg);
    uart_puts(msg);
    uart_puts("\n");
}

/* Leave each result on the LCD long enough to read it */
static void pause(void)
{
    if (lcd_ready)
        delay_ms(PAUSE_MS);
}

static int loopback_on(void)
{
    return (GPIO_IN & SW_LOOPBACK) != 0;
}

/* ---------------- result codes ---------------- */
#define R_PASS   0
#define R_FAIL   1
#define R_SKIP   2

/* ---------------- UART loopback ---------------- */
static void uart_drain(void)
{
    uart_flush();
    delay_us(200);                          /* last byte back through RX */
    while (!(UART_STATUS & UART_ST_RX_EMPTY))
        (void)UART_RXDATA;
}

static int uart_test(void)
{
    static const char pat[8] = {'L', 'O', 'O', 'P', 'B', 'A', 'C', 'K'};
    if (!loopback_on()) {
        report("UART  TX only");            /* nothing to compare without SW[7] */
        return R_SKIP;
    }
    uart_drain();
    int ok = 1;
    for (int i = 0; i < 8; i++) {
        UART_TXDATA = (uint8_t)pat[i];
        uint64_t end = timer_now() + 500u * (CLK_HZ / 1000000u);   /* 1 byte = 87 us */
        while ((UART_STATUS & UART_ST_RX_EMPTY) && timer_now() < end)
            ;
        if ((UART_STATUS & UART_ST_RX_EMPTY) || (char)UART_RXDATA != pat[i])
            ok = 0;
    }
    uart_puts("\n");
    uart_drain();
    report(ok ? "UART  LB PASS" : "UART  LB FAIL");
    return ok ? R_PASS : R_FAIL;
}

/* ---------------- SPI: loopback or SD card ---------------- */
static uint8_t spi_xfer(uint8_t b)
{
    SPI_TXDATA = b;
    while (SPI_STATUS & SPI_ST_RX_EMPTY)
        ;
    return (uint8_t)SPI_RXDATA;
}

static uint8_t sd_cmd(uint8_t cmd, uint32_t arg, uint8_t crc)
{
    spi_xfer(0xFF);
    spi_xfer(0x40u | cmd);
    spi_xfer((uint8_t)(arg >> 24));
    spi_xfer((uint8_t)(arg >> 16));
    spi_xfer((uint8_t)(arg >> 8));
    spi_xfer((uint8_t)arg);
    spi_xfer(crc);
    uint8_t r = 0xFF;
    for (int i = 0; i < 10 && r == 0xFF; i++)  /* NCR: up to 8 bytes */
        r = spi_xfer(0xFF);
    return r;
}

static int sd_test(void)
{
    int res;
    SPI_CTRL = 0;
    SPI_CLKDIV = 63;                          /* 50 MHz / (2 x 64) = 390 kHz, below 400 kHz */
    SPI_CTRL = 1;                             /* mode 0, MSB first */
    SPI_CS = 1;
    for (int i = 0; i < 10; i++)              /* >= 74 clocks with CS high */
        spi_xfer(0xFF);

    SPI_CS = 0;
    uint8_t r1 = sd_cmd(0, 0, 0x95);          /* GO_IDLE_STATE */
    uart_puts("SD CMD0  R1=");
    put_byte(r1);
    uart_puts(r1 == 0xFF ? "  (no card)\n" : "\n");
    if (r1 == 0xFF) {
        res = R_SKIP;
    } else if (r1 != 0x01) {
        res = R_FAIL;
    } else {
        r1 = sd_cmd(8, 0x1AA, 0x87);          /* SEND_IF_COND, 2.7-3.6 V, check pattern 0xAA */
        uint32_t r7 = 0;
        for (int i = 0; i < 4; i++)
            r7 = (r7 << 8) | spi_xfer(0xFF);
        uart_puts("SD CMD8  R1=");
        put_byte(r1);
        uart_puts(" R7=");
        uart_puthex(r7);
        uart_puts("\n");
        res = R_PASS;                         /* CMD0 answered: the SPI link works */
    }
    SPI_CS = 1;
    spi_xfer(0xFF);
    SPI_CTRL = 0;
    report(res == R_PASS ? "SPI   SD PASS" : res == R_SKIP ? "SPI   no SD card" : "SPI   SD FAIL");
    return res;
}

static int spi_test(void)
{
    static const uint8_t pat[8] = {0xA5, 0x5A, 0x3C, 0xC3, 0x00, 0xFF, 0x81, 0x7E};
    if (!loopback_on())
        return sd_test();
    SPI_CTRL = 0;
    SPI_CLKDIV = 4;                           /* 5 MHz */
    SPI_CTRL = 1;
    SPI_CS = 1;                               /* no device selected */
    int ok = 1;
    for (int i = 0; i < 8; i++)
        ok &= (spi_xfer(pat[i]) == pat[i]);
    SPI_CTRL = 0;
    report(ok ? "SPI   LB PASS" : "SPI   LB FAIL");
    return ok ? R_PASS : R_FAIL;
}

/* ---------------- I2C EEPROM (24LC32A, 32 Kbit, 2-byte address) ---------------- */
#define EE_WR   0xA0u
#define EE_RD   0xA1u

static uint32_t i2c_cmd(uint32_t cmd)
{
    I2C_CMD = cmd;
    while (!(I2C_ISR & 1u))
        ;
    I2C_ISR = 0x3u;
    return I2C_STATUS & I2C_ST_RX_NACK;
}

static uint32_t i2c_write(uint8_t b, uint32_t flags)
{
    I2C_TXDATA = b;
    return i2c_cmd(I2C_CMD_WRITE | flags);
}

static uint8_t i2c_read(uint32_t flags)
{
    i2c_cmd(I2C_CMD_READ | flags);
    return (uint8_t)I2C_RXDATA;
}

static int eeprom_wait_ready(void)
{
    for (int i = 0; i < 200; i++) {          /* write cycle is at most 5 ms */
        if (i2c_write(EE_WR, I2C_CMD_START) == 0) {
            i2c_cmd(I2C_CMD_STOP);
            return 0;
        }
    }
    i2c_cmd(I2C_CMD_STOP);
    return -1;
}

static int eeprom_test(void)
{
    const uint16_t addr = 0x0FF0;            /* last page, away from any user data */
    uint8_t wr[4] = {0xC0, 0xFF, 0xEE, (uint8_t)ticks};
    uint8_t rd[4];

    I2C_CTRL = 1;
    if (i2c_write(EE_WR, I2C_CMD_START)) {
        i2c_cmd(I2C_CMD_STOP);
        report("I2C   no ACK");
        return R_FAIL;
    }
    uint32_t nack = i2c_write((uint8_t)(addr >> 8), 0);
    nack |= i2c_write((uint8_t)addr, 0);
    for (int i = 0; i < 4; i++)
        nack |= i2c_write(wr[i], (i == 3) ? I2C_CMD_STOP : 0);
    if (nack || eeprom_wait_ready()) {
        report("I2C   wr FAIL");
        return R_FAIL;
    }
    nack = i2c_write(EE_WR, I2C_CMD_START);
    nack |= i2c_write((uint8_t)(addr >> 8), 0);
    nack |= i2c_write((uint8_t)addr, 0);
    nack |= i2c_write(EE_RD, I2C_CMD_START);
    for (int i = 0; i < 4; i++)
        rd[i] = i2c_read((i == 3) ? (I2C_CMD_NACK | I2C_CMD_STOP) : 0);

    int ok = (nack == 0);
    uart_puts("EEPROM @0x50: ");
    for (int i = 0; i < 4; i++) {
        ok &= (rd[i] == wr[i]);
        put_byte(rd[i]);
        uart_putc(' ');
    }
    uart_puts(ok ? "PASS\n" : "FAIL\n");
    report(ok ? "I2C   EE PASS" : "I2C   EE FAIL");
    return ok ? R_PASS : R_FAIL;
}

/* ---------------- timer interrupt ---------------- */
static int timer_test(void)
{
    uint32_t t0 = ticks;
    delay_ms(5000u / TICK_HZ);               /* 5 tick periods: 500 ms at 10 Hz */
    uint32_t n = ticks - t0;                 /* expect 5 ticks */
    char buf[17];
    char *p = str_cpy(buf, (n >= 4 && n <= 6) ? "TIMER PASS " : "TIMER FAIL ");
    p = str_dec(p, n, 1);
    str_cpy(p, " irq");
    report(buf);
    return (n >= 4 && n <= 6) ? R_PASS : R_FAIL;
}

/* ---------------- self-test ---------------- */
static void self_test(void)
{
    static const char name[4] = {'U', 'S', 'I', 'T'};
    int res[4];

    gpio_update(0, GP_LED_TEST);
    uart_puts("--- self-test, loopback ");
    uart_puts(loopback_on() ? "ON\n" : "OFF\n");
    res[0] = uart_test();
    pause();
    res[1] = spi_test();
    pause();
    res[2] = eeprom_test();
    pause();
    res[3] = timer_test();
    pause();

    int run = 0, pass = 0;
    for (int i = 0; i < 4; i++) {
        run += (res[i] != R_SKIP);
        pass += (res[i] == R_PASS);
    }
    char *buf = summary;
    char *p = str_cpy(buf, (pass == run) ? "PASS " : "FAIL ");
    p = str_dec(p, (uint32_t)pass, 1);
    *p++ = '/';
    p = str_dec(p, (uint32_t)run, 1);
    *p++ = ' ';
    if (pass != run) {
        for (int i = 0; i < 4; i++)
            if (res[i] == R_FAIL)
                *p++ = name[i];
        *p = 0;
    } else if (run < 4) {
        str_cpy(p, "SW7=LB");               /* hint: loopback tests UART and SPI */
    } else {
        str_cpy(p, "ALL");
    }
    report(buf);
    gpio_update(GP_LED_TEST, 0);
}

#pragma GCC push_options
#pragma GCC optimize("Os", "no-tree-loop-distribute-patterns")  /* small code, speed does not matter */
/* ---------------- instruction mode (key 'c') ----------------
   The typed instruction is encoded into a 32-bit word, written into a small
   code buffer in SRAM and executed by the core (one port for code and data,
   no cache). Operands: rs1 = a0, rs2 = a1, rd = a2. mcycle is read just
   before and after the instruction; the cost of the two reads is subtracted. */
#define SCRATCH_WORDS 16
static uint32_t scratch[SCRATCH_WORDS];       /* stores are allowed only into these words */
#define SCRATCH_LO    ((uint32_t)scratch)
#define SCRATCH_HI    ((uint32_t)(scratch + SCRATCH_WORDS))
static uint32_t code[8];                      /* the instruction under test runs here */
static uint32_t base_cycles;

#define X_RD   12u                            /* a2 */
#define X_RS1  10u                            /* a0 */
#define X_RS2  11u                            /* a1 */
#define CSRR_T0  0xB00022F3u                  /* csrrs t0, mcycle, x0 */
#define CSRR_T1  0xB0002373u                  /* csrrs t1, mcycle, x0 */
#define RET      0x00008067u                  /* jalr x0, 0(ra) */
#define NOP      0x00000013u                  /* addi x0, x0, 0 */

enum { F_R, F_I, F_SH, F_LD, F_ST, F_BR, F_LUI, F_AUIPC, F_JAL, F_JALR, F_CSR, F_CSRI, F_SYS, F_NO };
enum { D_S, D_U, D_H };                       /* result shown as signed, unsigned or hex */

typedef struct { char n[7]; uint8_t fmt, f3, x, disp; } insn_t;
static const insn_t insns[] = {
    {"add", F_R, 0, 0x00, D_S}, {"sub", F_R, 0, 0x20, D_S}, {"sll", F_R, 1, 0x00, D_H},
    {"slt", F_R, 2, 0x00, D_S}, {"sltu", F_R, 3, 0x00, D_U}, {"xor", F_R, 4, 0x00, D_H},
    {"srl", F_R, 5, 0x00, D_H}, {"sra", F_R, 5, 0x20, D_H}, {"or", F_R, 6, 0x00, D_H},
    {"and", F_R, 7, 0x00, D_H},
    {"mul", F_R, 0, 0x01, D_S}, {"mulh", F_R, 1, 0x01, D_S}, {"mulhsu", F_R, 2, 0x01, D_S},
    {"mulhu", F_R, 3, 0x01, D_U}, {"div", F_R, 4, 0x01, D_S}, {"divu", F_R, 5, 0x01, D_U},
    {"rem", F_R, 6, 0x01, D_S}, {"remu", F_R, 7, 0x01, D_U},
    {"addi", F_I, 0, 0, D_S}, {"slti", F_I, 2, 0, D_S}, {"sltiu", F_I, 3, 0, D_U},
    {"xori", F_I, 4, 0, D_H}, {"ori", F_I, 6, 0, D_H}, {"andi", F_I, 7, 0, D_H},
    {"slli", F_SH, 1, 0x00, D_H}, {"srli", F_SH, 5, 0x00, D_H}, {"srai", F_SH, 5, 0x20, D_H},
    {"lb", F_LD, 0, 0, D_S}, {"lh", F_LD, 1, 0, D_S}, {"lw", F_LD, 2, 0, D_H},
    {"lbu", F_LD, 4, 0, D_U}, {"lhu", F_LD, 5, 0, D_U},
    {"sb", F_ST, 0, 0, D_H}, {"sh", F_ST, 1, 0, D_H}, {"sw", F_ST, 2, 0, D_H},
    {"beq", F_BR, 0, 0, 0}, {"bne", F_BR, 1, 0, 0}, {"blt", F_BR, 4, 0, 0},
    {"bge", F_BR, 5, 0, 0}, {"bltu", F_BR, 6, 0, 0}, {"bgeu", F_BR, 7, 0, 0},
    {"lui", F_LUI, 0, 0, D_H}, {"auipc", F_AUIPC, 0, 0, D_H},
    {"jal", F_JAL, 0, 0, D_H}, {"jalr", F_JALR, 0, 0, D_H},
    {"csrrw", F_CSR, 1, 0, D_H}, {"csrrs", F_CSR, 2, 0, D_H}, {"csrrc", F_CSR, 3, 0, D_H},
    {"csrr", F_CSR, 2, 1, D_H},               /* pseudo: csrrs rd, csr, x0 */
    {"csrrwi", F_CSRI, 5, 0, D_H}, {"csrrsi", F_CSRI, 6, 0, D_H}, {"csrrci", F_CSRI, 7, 0, D_H},
    {"ecall", F_SYS, 0, 0, 0}, {"ebreak", F_SYS, 0, 1, 0}, {"fence", F_SYS, 0, 2, 0},
    {"mret", F_NO, 0, 0, 0}, {"wfi", F_NO, 0, 0, 0},
};
#define N_INSNS ((int)(sizeof insns / sizeof insns[0]))

typedef struct { char n[9]; uint16_t num; } csr_t;
static const csr_t csrs[] = {
    {"mscratch", 0x340}, {"mstatus", 0x300}, {"misa", 0x301}, {"mie", 0x304}, {"mtvec", 0x305},
    {"mepc", 0x341}, {"mcause", 0x342}, {"mip", 0x344}, {"mcycle", 0xB00}, {"minstret", 0xB02},
    {"cycle", 0xC00}, {"instret", 0xC02}, {"mhartid", 0xF14},
};

__attribute__((noinline)) static void put_hex(uint32_t v) { uart_puthex(v); }
__attribute__((noinline)) static void put_dec(uint32_t v) { uart_putdec(v); }

static int is_space(char c) { return c == ' ' || c == '\t' || c == ','; }
static int is_alpha(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }

/* Word of n letters at p equals the string s */
static int word_eq(const char *p, int n, const char *s)
{
    for (int i = 0; i < n; i++)
        if (p[i] != s[i])
            return 0;
    return s[n] == 0;
}

/* Number: decimal (optional '-') or 0x hex. Returns 1 if one was read. */
static int parse_num(const char **pp, uint32_t *v)
{
    const char *p = *pp;
    int neg = 0, digits = 0;
    uint32_t x = 0;
    while (is_space(*p))
        p++;
    if (*p == '-') {
        neg = 1;
        p++;
    }
    if (p[0] == '0' && (p[1] == 'x' || p[1] == 'X')) {
        p += 2;
        for (;; p++, digits++) {
            char c = *p;
            uint32_t d;
            if (c >= '0' && c <= '9')      d = (uint32_t)(c - '0');
            else if (c >= 'a' && c <= 'f') d = (uint32_t)(c - 'a' + 10);
            else if (c >= 'A' && c <= 'F') d = (uint32_t)(c - 'A' + 10);
            else break;
            x = (x << 4) | d;
        }
    } else {
        for (; *p >= '0' && *p <= '9'; p++, digits++)
            x = x * 10u + (uint32_t)(*p - '0');
    }
    if (!digits)
        return 0;
    *v = neg ? (uint32_t)(-(int32_t)x) : x;
    *pp = p;
    return 1;
}

/* Word (letters) at *pp: returns its length and moves *pp past it */
static int parse_word(const char **pp, const char **w)
{
    const char *p = *pp;
    int n = 0;
    while (is_space(*p))
        p++;
    while (is_alpha(p[n]))
        n++;
    *w = p;
    *pp = p + n;
    return n;
}

static int find_insn(const char *w, int n)
{
    for (int i = 0; i < N_INSNS; i++)
        if (word_eq(w, n, insns[i].n))
            return i;
    return -1;
}

static int find_name(const char *s)
{
    int n = 0;
    while (s[n])
        n++;
    return find_insn(s, n);
}

/* Operator symbol between two numbers -> R-type instruction */
static int parse_sym(const char **pp)
{
    static const char syms[][4] = { ">>>", ">>", "<<", "+", "-", "*", "/", "%", "&", "|", "^" };
    static const char names[][4] = { "sra", "srl", "sll", "add", "sub", "mul", "div", "rem", "and", "or", "xor" };
    const char *p = *pp;
    while (is_space(*p))
        p++;
    for (int i = 0; i < 11; i++) {
        const char *s = syms[i];
        int n = 0;
        while (s[n] && p[n] == s[n])
            n++;
        if (!s[n]) {
            *pp = p + n;
            return find_name(names[i]);
        }
    }
    return -1;
}

/* SW3..SW1 select the operation when only two numbers are typed */
static int sw_op(void)
{
    static const char names[8][4] = { "add", "sub", "and", "or", "xor", "mul", "div", "rem" };
    return find_name(names[(GPIO_IN >> 1) & 7u]);
}

static uint32_t enc_r(uint32_t f7, uint32_t f3, uint32_t opc)
{
    return (f7 << 25) | (X_RS2 << 20) | (X_RS1 << 15) | (f3 << 12) | (X_RD << 7) | opc;
}

static uint32_t enc_i(uint32_t imm, uint32_t rs1, uint32_t f3, uint32_t rd, uint32_t opc)
{
    return (imm << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | opc;
}

static uint32_t enc_b(uint32_t imm, uint32_t f3)
{
    return (((imm >> 12) & 1u) << 31) | (((imm >> 5) & 0x3Fu) << 25) | (X_RS2 << 20) | (X_RS1 << 15) |
           (f3 << 12) | (((imm >> 1) & 0xFu) << 8) | (((imm >> 11) & 1u) << 7) | 0x63u;
}

/* Run code[] with a0, a1; returns a2, sets *cyc to the cycles between the two mcycle reads */
__attribute__((noinline)) static uint32_t run_code(uint32_t x0, uint32_t x1, uint32_t *cyc)
{
    register uint32_t a0 __asm__("a0") = x0;
    register uint32_t a1 __asm__("a1") = x1;
    register uint32_t a2 __asm__("a2") = 0;
    register uint32_t t0 __asm__("t0");
    register uint32_t t1 __asm__("t1");
    uint32_t mstatus = csr_read(mstatus);
    csr_clear(mstatus, MSTATUS_MIE);          /* no interrupt inside the measurement */
    __asm__ volatile ("fence\n\tjalr ra, 0(%5)"
                      : "=&r"(t0), "=&r"(t1), "+r"(a2), "+r"(a0), "+r"(a1)
                      : "r"(code)
                      : "ra", "memory");
    if (mstatus & MSTATUS_MIE)
        csr_set(mstatus, MSTATUS_MIE);
    *cyc = t1 - t0;
    return a2;
}

static char *str_hex8(char *d, uint32_t v)
{
    for (int i = 28; i >= 0; i -= 4)
        *d++ = "0123456789ABCDEF"[(v >> i) & 0xF];
    *d = 0;
    return d;
}

static char *str_val(char *d, uint32_t v, int disp)
{
    if (disp == D_H)
        return str_hex8(str_cpy(d, "0x"), v);
    if (disp == D_S && (int32_t)v < 0) {
        *d++ = '-';
        v = (uint32_t)(-(int32_t)v);
    }
    return str_dec(d, v, 1);
}

static void calc_help(void)
{
    uart_puts("type one RV32IM instruction (rs1=a0 rs2=a1 rd=a2), e.g.\n"
              "  add 5 3 | 5 + 3 | addi 5 -3 | slli 1 4 | lui 0x12345 | beq 7 7 | jal | ecall\n"
              "  lw <addr> | sw <addr> <val>, store into 0x");
    put_hex(SCRATCH_LO);
    uart_puts("..0x");
    put_hex(SCRATCH_HI - 1);
    uart_puts(" only\n  csrr mcycle | csrrw mscratch 0x55 | <a> <b>: op from SW3..SW1 | q quit\n");
}

__attribute__((noinline)) static void calc_line(const char *s)
{
    const char *p = s, *w;
    uint32_t a = 0, b = 0, imm = 0, csr = 0, word, res, cyc;
    int k, n, fmt;
    char l0[40], l1[40], *q;

    n = parse_word(&p, &w);
    if (!n) {
        if (*w == '?') {
            calc_help();
            return;
        }
        if (!parse_num(&p, &a))
            goto bad;
        k = parse_sym(&p);
        if (k < 0) {                          /* "<a> <b>": op from the switches */
            k = sw_op();
            uart_puts("  op from SW3..SW1: ");
            uart_puts(insns[k].n);
            uart_puts("\n");
        }
        if (!parse_num(&p, &b))
            goto bad;
    } else {
        k = find_insn(w, n);
        if (k < 0)
            goto bad;
    }
    fmt = insns[k].fmt;
    if (fmt == F_NO) {
        uart_puts("  not run here: it would change where the firmware runs\n");
        return;
    }

    /* operands */
    if (n) {
        if (fmt == F_R || fmt == F_BR) {
            if (!parse_num(&p, &a) || !parse_num(&p, &b))
                goto bad;
        } else if (fmt == F_I || fmt == F_SH) {
            if (!parse_num(&p, &a) || !parse_num(&p, &imm))
                goto bad;
            if (fmt == F_I ? (int32_t)imm < -2048 || (int32_t)imm > 2047 : imm > 31)
                goto range;
        } else if (fmt == F_LD || fmt == F_ST) {
            if (!parse_num(&p, &a) || (fmt == F_ST && !parse_num(&p, &b)))
                goto bad;
            if (fmt == F_ST && (a < SCRATCH_LO || a >= SCRATCH_HI))
                goto range;
        } else if (fmt == F_LUI || fmt == F_AUIPC) {
            if (!parse_num(&p, &imm))
                goto bad;
            if (imm > 0xFFFFF)
                goto range;
        } else if (fmt == F_CSR || fmt == F_CSRI) {
            int m = parse_word(&p, &w);
            if (m) {
                for (unsigned i = 0; i < sizeof csrs / sizeof csrs[0]; i++)
                    if (word_eq(w, m, csrs[i].n))
                        csr = csrs[i].num | 0x1000u;
                if (!csr)
                    goto bad;
                csr &= 0xFFFu;
            } else if (!parse_num(&p, &csr) || csr > 0xFFF) {
                goto bad;
            }
            if (!insns[k].x && !parse_num(&p, &a))
                goto bad;
            /* only mscratch may be written: the firmware needs the others */
            if ((fmt == F_CSRI && a > 31) || (csr != 0x340u && (a != 0 || insns[k].f3 == 1 || insns[k].f3 == 5)))
                goto range;
        }
    }

    /* encode: code[0] = mcycle read, code[1] = the instruction, then mcycle read + ret */
    code[0] = CSRR_T0;
    code[2] = CSRR_T1;
    code[3] = RET;
    switch (fmt) {
    case F_R:     word = enc_r(insns[k].x, insns[k].f3, 0x33u); break;
    case F_I:     word = enc_i(imm & 0xFFFu, X_RS1, insns[k].f3, X_RD, 0x13u); break;
    case F_SH:    word = enc_i(imm | ((uint32_t)insns[k].x << 5), X_RS1, insns[k].f3, X_RD, 0x13u); break;
    case F_LD:    word = enc_i(0, X_RS1, insns[k].f3, X_RD, 0x03u); break;
    case F_ST:    word = (X_RS2 << 20) | (X_RS1 << 15) | ((uint32_t)insns[k].f3 << 12) | 0x23u; break;
    case F_LUI:   word = (imm << 12) | (X_RD << 7) | 0x37u; break;
    case F_AUIPC: word = (imm << 12) | (X_RD << 7) | 0x17u; break;
    case F_CSR:   word = enc_i(csr, insns[k].x || !a ? 0 : X_RS1, insns[k].f3, X_RD, 0x73u); break;
    case F_CSRI:  word = enc_i(csr, a, insns[k].f3, X_RD, 0x73u); break;
    case F_SYS:   word = insns[k].x == 2 ? 0x0FF0000Fu : (insns[k].x ? 0x00100073u : 0x00000073u); break;
    case F_BR:                                /* taken: jump to code[5..7], a2 = 1 */
        word = enc_b(16, insns[k].f3);
        code[4] = RET;
        code[5] = CSRR_T1;
        code[6] = enc_i(1, 0, 0, X_RD, 0x13u);
        code[7] = RET;
        break;
    case F_JAL:                               /* jump over code[2]: rd = &code[2] */
        word = (8u << 20) | (X_RD << 7) | 0x6Fu;   /* jal a2, +8 */
        code[2] = NOP;
        code[3] = CSRR_T1;
        code[4] = RET;
        break;
    default:                                  /* jalr a2, 0(a0) with a0 = &code[3] */
        word = enc_i(0, X_RS1, 0, X_RD, 0x67u);
        a = (uint32_t)&code[3];
        code[2] = NOP;
        code[3] = CSRR_T1;
        code[4] = RET;
        break;
    }
    code[1] = word;

    last_exc = 0;
    res = run_code(a, b, &cyc);
    cyc -= base_cycles;

    /* report: terminal line and LCD "<insn> <machine code>" / "= <result> <n>c" */
    uart_puts("  ");
    uart_puts(insns[k].n);
    uart_puts("  [0x");
    put_hex(word);
    uart_puts("]  ");
    q = str_cpy(l0, insns[k].n);
    *q++ = ' ';
    str_hex8(q, word);
    if (last_exc) {
        q = str_cpy(l1, "trap mcause ");
        str_dec(q, last_exc, 1);
        uart_puts("-> ");
        uart_puts(l1);
        uart_puts(last_exc == 11 ? " (ecall)\n" : last_exc == 3 ? " (ebreak)\n" :
                  last_exc == 5 ? " (load fault: DECERR)\n" : last_exc == 4 ? " (misaligned load)\n" : "\n");
    } else {
        if (fmt == F_BR) {
            str_cpy(l1, res ? "taken" : "not taken");
        } else if (fmt == F_ST) {
            q = str_cpy(l1, "mem=");
            str_hex8(q, REG32(a & ~3u));
        } else if (fmt == F_SYS) {
            str_cpy(l1, "done");
        } else {
            q = str_cpy(l1, "= ");
            str_val(q, res, insns[k].disp);
        }
        uart_puts("-> ");
        uart_puts(l1[0] == '=' ? l1 + 2 : l1);
        if (fmt != F_BR && fmt != F_ST && fmt != F_SYS && insns[k].disp != D_H) {
            uart_puts(" (0x");
            put_hex(res);
            uart_puts(")");
        }
        if (fmt == F_JAL || fmt == F_JALR || fmt == F_AUIPC) {
            uart_puts(", pc = 0x");
            put_hex((uint32_t)&code[1]);
        }
        uart_puts(", ");
        put_dec(cyc);
        uart_puts(" cycles\n");
        q = l1;
        while (*q)
            q++;
        if (q - l1 < 12) {
            *q++ = ' ';
            q = str_dec(q, cyc, 1);
            str_cpy(q, "c");
        }
    }
    lcd_line(0, l0);
    lcd_line(1, l1);
    return;
bad:
    uart_puts("  ? not understood (type ? for help)\n");
    return;
range:
    uart_puts("  operand not allowed: imm/shamt range, store outside scratch, or CSR write other than mscratch\n");
}

__attribute__((noinline)) static void calc_mode(void)
{
    char line[41];
    int n = 0;
    int last_op = sw_op();

    if (loopback_on()) {
        uart_puts("\ninstruction mode needs SW7 = 0 (loopback would echo our own output)\n");
        return;
    }
    code[0] = CSRR_T0;                        /* cost of the two mcycle reads */
    code[1] = CSRR_T1;
    code[2] = RET;
    run_code(0, 0, &base_cycles);

    lcd_line(0, "RV32IM INSN MODE");
    lcd_line(1, "type on the PC");
    uart_puts("\n");
    calc_help();
    uart_puts("calc> ");
    for (;;) {
        int op = sw_op();
        if (op != last_op) {                  /* switch feedback, no typing needed */
            last_op = op;
            uart_puts("[SW3..SW1 -> ");
            uart_puts(insns[op].n);
            uart_puts("]\n");
            lcd_line(1, insns[op].n);
        }
        if (UART_STATUS & UART_ST_RX_EMPTY)
            continue;
        char c = (char)UART_RXDATA;
        if (c == '\r' || c == '\n') {
            if (!n)
                continue;                     /* second half of CR LF */
            uart_puts("\n");
            line[n] = 0;
            n = 0;
            if ((line[0] == 'q' || line[0] == 'Q') && line[1] == 0)
                break;
            calc_line(line);
            uart_puts("calc> ");
        } else if (c == 0x08 || c == 0x7F) {
            if (n) {
                n--;
                uart_puts("\b \b");
            }
        } else if (c >= ' ' && c <= '~' && n < 40) {
            line[n++] = c;
            uart_putc(c);
        }
    }
    uart_puts("left instruction mode\n");
    sw_events = 0;                            /* switch moves while in the mode */
}
#pragma GCC pop_options

static void help(void)
{
    uart_puts("keys: ? help, ! self-test, @ ticks, c instruction mode; other keys echo and show on the LCD\n"
              "SW7=1 loopback (UART TX->RX, SPI MOSI->MISO), SW0 up = self-test,\n"
              "SW1..SW6 up prints a message (GPIO edge -> IRQ controller -> MEI)\n");
}

int main(void)
{
    uint32_t last_sec = 0xFFFFFFFFu;
    char typed[17];
    int ntyped = 0;
    char buf[17];

    uart_init(433);                           /* 115200 baud at 50 MHz */
    uart_puts("\n=== RISC-V SoC on DE2-115 ===\n");
    help();

    gpio_shadow = 0;
    GPIO_OUT = 0;
    GPIO_OE = 0xFF;
    GPIO_IS = 0xFF;
    GPIO_IE = 0x7F;                           /* SW[6:0] rising edges */
    IRQC_ENABLE = 1u << 3;                    /* GPIO source */

    TIMER_TCR = 0;
    TIMER_TDR1 = 0;
    TIMER_TDR0 = 0;
    timer_set_cmp(TICK_CYCLES);
    TIMER_TIER = 1;
    TIMER_TCR = 1;                            /* count every clock */

    csr_set(mie, MIE_MTIE | MIE_MEIE);
    csr_set(mstatus, MSTATUS_MIE);

    /* First self-test on the UART only: it overlaps the LCD power-on wait.
       Later runs (SW0, key '!') show every step on the LCD as well. */
    self_test();
    lcd_init();
    lcd_ready = 1;
    lcd_line(0, "RISC-V SoC");
    lcd_line(1, summary);
    sw_events = 0;                            /* ignore switch moves during the test */

    for (;;) {
        uint32_t sec = ticks / TICK_HZ;
        if (sec != last_sec) {                /* line 1: "RISC-V SoC 0042s" */
            last_sec = sec;
            char *p = str_cpy(buf, "RISC-V SoC ");
            p = str_dec(p, sec % 10000u, 4);
            str_cpy(p, "s");
            lcd_line(0, buf);
        }
        if (sw_events) {
            csr_clear(mstatus, MSTATUS_MIE);
            uint32_t ev = sw_events;
            sw_events = 0;
            csr_set(mstatus, MSTATUS_MIE);
            for (uint32_t n = 1; n < 7; n++) {
                if (ev & (1u << n)) {
                    char *p = str_cpy(buf, "SW");
                    *p++ = (char)('0' + n);
                    str_cpy(p, " up, GPIO IRQ");
                    report(buf);
                }
            }
            if (ev & 1u) {
                self_test();
            }
        }
        if (!(UART_STATUS & UART_ST_RX_EMPTY)) {
            char c = (char)UART_RXDATA;
            if (loopback_on())
                continue;                     /* our own output coming back */
            switch (c) {
            case '?': help(); break;
            case '!': self_test(); break;
            case '@': uart_puts("ticks="); uart_putdec(ticks); uart_puts("\n"); break;
            case 'c':
                calc_mode();
                ntyped = 0;
                last_sec = 0xFFFFFFFFu;       /* redraw line 1 */
                lcd_line(1, summary);
                break;
            case '\r':
            case '\n':
                uart_puts("\n");
                ntyped = 0;
                break;
            default:
                uart_putc(c);
                if (c >= ' ' && c <= '~') {   /* line 2 shows the typed text */
                    if (ntyped == 16) {
                        for (int i = 0; i < 15; i++)
                            typed[i] = typed[i + 1];
                        ntyped = 15;
                    }
                    typed[ntyped++] = c;
                    typed[ntyped] = 0;
                    lcd_line(1, typed);
                }
                break;
            }
        }
    }
}
