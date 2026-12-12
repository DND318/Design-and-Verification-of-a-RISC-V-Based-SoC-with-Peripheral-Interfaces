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
static void lcd_line(uint32_t row, const char *s)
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

static void help(void)
{
    uart_puts("keys: ? help, ! self-test, @ ticks; other keys echo and show on the LCD\n"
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
