// DE2-115 board demo: self-test of every peripheral, results on the LCD and UART
#pragma GCC optimize("Os", "no-tree-loop-distribute-patterns")

__asm__(".global __stack_reserve\n.set __stack_reserve, 768");
#include "soc.h"

#ifdef SIM
#define TICK_HZ       1000u
#define PAUSE_MS      2u
#define STATUS_TICKS  20u
#define I2C_FAST      1
#else
#define TICK_HZ       10u
#define PAUSE_MS      700u
#define STATUS_TICKS  TICK_HZ
#endif
#define TICK_CYCLES   (CLK_HZ / TICK_HZ)

#define GP_LCD_RS     (1u << 4)
#define GP_LCD_EN     (1u << 5)
#define GP_LED_TEST   (1u << 6)
#define GP_LED_BEAT   (1u << 7)
#define SW_LOOPBACK   (1u << 7)
#define EV_KEY1       (1u << 6)

static volatile uint32_t ticks;
static volatile uint32_t sw_events;
static volatile uint32_t last_exc;
static volatile uint32_t gpio_shadow;
static uint32_t lcd_ready;
static char     summary[17];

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
    TIMER_TCMP1 = 0xFFFFFFFFu;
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

static void gpio_update(uint32_t clear, uint32_t set)
{
    uint32_t mstatus = csr_read(mstatus);
    csr_clear(mstatus, MSTATUS_MIE);
    gpio_shadow = (gpio_shadow & ~clear) | set;
    GPIO_OUT = gpio_shadow;
    if (mstatus & MSTATUS_MIE)
        csr_set(mstatus, MSTATUS_MIE);
}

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
        if (IRQC_ID == 4) {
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

static void lcd_nibble(uint32_t rs, uint32_t n)
{
    uint32_t bits = (n & 0xFu) | (rs ? GP_LCD_RS : 0u);
    gpio_update(0x0Fu | GP_LCD_RS | GP_LCD_EN, bits);
    delay_us(1);
    gpio_update(0, GP_LCD_EN);
    delay_us(1);
    gpio_update(GP_LCD_EN, 0);
    delay_us(1);
}

static void lcd_write(uint32_t rs, uint8_t b)
{
    lcd_nibble(rs, b >> 4);
    lcd_nibble(rs, b);
    delay_us(50);
}

static void lcd_cmd(uint8_t c)
{
    lcd_write(0, c);
    if (c <= 0x03u)
        delay_ms(2);
}

static void lcd_init(void)
{
    delay_ms(50);
    lcd_nibble(0, 0x3);
    delay_ms(5);
    lcd_nibble(0, 0x3);
    delay_us(200);
    lcd_nibble(0, 0x3);
    delay_us(200);
    lcd_nibble(0, 0x2);
    delay_us(200);
    lcd_cmd(0x28);
    lcd_cmd(0x08);
    lcd_cmd(0x01);
    lcd_cmd(0x06);
    lcd_cmd(0x0C);
}

__attribute__((noinline)) static void lcd_line(uint32_t row, const char *s)
{
    lcd_cmd(row ? 0xC0 : 0x80);
    for (int i = 0; i < 16; i++)
        lcd_write(1, (uint8_t)(*s ? *s++ : ' '));
}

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

static void report(const char *msg)
{
    if (lcd_ready)
        lcd_line(1, msg);
    uart_puts(msg);
    uart_puts("\n");
}

static void pause(void)
{
    if (lcd_ready)
        delay_ms(PAUSE_MS);
}

static int loopback_on(void)
{
    return (GPIO_IN & SW_LOOPBACK) != 0;
}

#define R_PASS   0
#define R_FAIL   1
#define R_SKIP   2

static void uart_drain(void)
{
    uart_flush();
    delay_us(200);
    while (!(UART_STATUS & UART_ST_RX_EMPTY))
        (void)UART_RXDATA;
}

static int uart_test(void)
{
    static const char pat[8] = {'L', 'O', 'O', 'P', 'B', 'A', 'C', 'K'};
    if (!loopback_on()) {
        report("UART  TX only");
        return R_SKIP;
    }
    uart_drain();
    int ok = 1;
    for (int i = 0; i < 8; i++) {
        UART_TXDATA = (uint8_t)pat[i];
        uint64_t end = timer_now() + 500u * (CLK_HZ / 1000000u);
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

static uint8_t spi_xfer(uint8_t b)
{
    SPI_TXDATA = b;
    while (SPI_STATUS & SPI_ST_RX_EMPTY)
        ;
    return (uint8_t)SPI_RXDATA;
}

static int32_t temp_q;

static int max_read(void)
{
    if (loopback_on())
        return -1;
    SPI_CTRL = 0;
    SPI_CLKDIV = 24;
    SPI_CTRL = 1;
    SPI_CS = 0;
    uint32_t v = (uint32_t)spi_xfer(0) << 8;
    v |= spi_xfer(0);
    SPI_CS = 1;
    SPI_CTRL = 0;
    if (v & 0x8002u)
        return -1;
    temp_q = (int32_t)(v >> 3);
    return (v & 4u) ? 1 : 0;
}

static char *str_temp(char *d)
{
    d = str_dec(d, (uint32_t)temp_q >> 2, 1);
    *d++ = '.';
    return str_dec(d, (uint32_t)(temp_q & 3) * 25u, 2);
}

static int max_test(void)
{
    char buf[17];
    int r = max_read();
    if (r < 0) {
        report("SPI   no MAX6675");
        return R_SKIP;
    }
    if (r)
        str_cpy(buf, "SPI   TC open");
    else
        str_cpy(str_temp(str_cpy(buf, "SPI   TC ")), "C");
    report(buf);
    return R_PASS;
}

static int spi_test(void)
{
    static const uint8_t pat[8] = {0xA5, 0x5A, 0x3C, 0xC3, 0x00, 0xFF, 0x81, 0x7E};
    if (!loopback_on())
        return max_test();
    SPI_CTRL = 0;
    SPI_CLKDIV = 4;
    SPI_CTRL = 1;
    SPI_CS = 1;
    int ok = 1;
    for (int i = 0; i < 8; i++)
        ok &= (spi_xfer(pat[i]) == pat[i]);
    SPI_CTRL = 0;
    report(ok ? "SPI   LB PASS" : "SPI   LB FAIL");
    return ok ? R_PASS : R_FAIL;
}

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
    for (int i = 0; i < 200; i++) {
        if (i2c_write(EE_WR, I2C_CMD_START) == 0) {
            i2c_cmd(I2C_CMD_STOP);
            return 0;
        }
    }
    i2c_cmd(I2C_CMD_STOP);
    return -1;
}

static int i2c_probe(uint8_t addr8);

static int eeprom_test(void)
{
    const uint16_t addr = 0x0FF0;
    uint8_t wr[4] = {0xC0, 0xFF, 0xEE, (uint8_t)ticks};
    uint8_t rd[4];

    I2C_CTRL = 1;
    if (i2c_write(EE_WR, I2C_CMD_START)) {
        i2c_cmd(I2C_CMD_STOP);
        report("I2C   no EEPROM");
        return R_SKIP;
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
    uart_puts("I2C bus: RTC @0x68 ");
    uart_puts(i2c_probe(0xD0) ? "ACK" : "no ACK");
    uart_puts(", OLED @0x3C ");
    uart_puts(i2c_probe(0x78) ? "ACK\n" : "no ACK\n");
    report(ok ? "I2C   EE PASS" : "I2C   EE FAIL");
    return ok ? R_PASS : R_FAIL;
}

static int i2c_probe(uint8_t addr8)
{
    uint32_t nack = i2c_write(addr8, I2C_CMD_START);
    i2c_cmd(I2C_CMD_STOP);
    return nack == 0;
}

#define RTC_WR  0xD0u
static uint8_t rtc[7];

static int rtc_read(void)
{
    uint32_t nack = i2c_write(RTC_WR, I2C_CMD_START);
    nack |= i2c_write(0, 0);
    nack |= i2c_write(RTC_WR | 1u, I2C_CMD_START);
    if (nack) {
        i2c_cmd(I2C_CMD_STOP);
        return 0;
    }
    for (int i = 0; i < 7; i++)
        rtc[i] = i2c_read((i == 6) ? (I2C_CMD_NACK | I2C_CMD_STOP) : 0);
    return 1;
}

static void rtc_write(const uint8_t *v)
{
    i2c_write(RTC_WR, I2C_CMD_START);
    i2c_write(0, 0);
    for (int i = 0; i < 7; i++)
        i2c_write(v[i], (i == 6) ? I2C_CMD_STOP : 0);
}

static char *str_bcd(char *d, uint8_t v, char sep)
{
    *d++ = (char)('0' + (v >> 4));
    *d++ = (char)('0' + (v & 0xF));
    *d++ = sep;
    *d = 0;
    return d;
}

static void rtc_init(void)
{
    static const uint8_t start[7] = {0x00, 0x00, 0x00, 0x01, 0x01, 0x01, 0x26};
    if (rtc_read() && (rtc[0] & 0x80u))
        rtc_write(start);
}

#define OLED_WR 0x78u
static uint32_t oled_ok;

static const uint8_t font5x7[95][5] = {
    {0x00,0x00,0x00,0x00,0x00}, {0x00,0x00,0x5F,0x00,0x00}, {0x00,0x07,0x00,0x07,0x00}, {0x14,0x7F,0x14,0x7F,0x14},
    {0x24,0x2A,0x7F,0x2A,0x12}, {0x23,0x13,0x08,0x64,0x62}, {0x36,0x49,0x55,0x22,0x50}, {0x00,0x05,0x03,0x00,0x00},
    {0x00,0x1C,0x22,0x41,0x00}, {0x00,0x41,0x22,0x1C,0x00}, {0x14,0x08,0x3E,0x08,0x14}, {0x08,0x08,0x3E,0x08,0x08},
    {0x00,0x50,0x30,0x00,0x00}, {0x08,0x08,0x08,0x08,0x08}, {0x00,0x60,0x60,0x00,0x00}, {0x20,0x10,0x08,0x04,0x02},
    {0x3E,0x51,0x49,0x45,0x3E}, {0x00,0x42,0x7F,0x40,0x00}, {0x42,0x61,0x51,0x49,0x46}, {0x21,0x41,0x45,0x4B,0x31},
    {0x18,0x14,0x12,0x7F,0x10}, {0x27,0x45,0x45,0x45,0x39}, {0x3C,0x4A,0x49,0x49,0x30}, {0x01,0x71,0x09,0x05,0x03},
    {0x36,0x49,0x49,0x49,0x36}, {0x06,0x49,0x49,0x29,0x1E}, {0x00,0x36,0x36,0x00,0x00}, {0x00,0x56,0x36,0x00,0x00},
    {0x08,0x14,0x22,0x41,0x00}, {0x14,0x14,0x14,0x14,0x14}, {0x00,0x41,0x22,0x14,0x08}, {0x02,0x01,0x51,0x09,0x06},
    {0x32,0x49,0x79,0x41,0x3E}, {0x7E,0x11,0x11,0x11,0x7E}, {0x7F,0x49,0x49,0x49,0x36}, {0x3E,0x41,0x41,0x41,0x22},
    {0x7F,0x41,0x41,0x22,0x1C}, {0x7F,0x49,0x49,0x49,0x41}, {0x7F,0x09,0x09,0x09,0x01}, {0x3E,0x41,0x49,0x49,0x7A},
    {0x7F,0x08,0x08,0x08,0x7F}, {0x00,0x41,0x7F,0x41,0x00}, {0x20,0x40,0x41,0x3F,0x01}, {0x7F,0x08,0x14,0x22,0x41},
    {0x7F,0x40,0x40,0x40,0x40}, {0x7F,0x02,0x0C,0x02,0x7F}, {0x7F,0x04,0x08,0x10,0x7F}, {0x3E,0x41,0x41,0x41,0x3E},
    {0x7F,0x09,0x09,0x09,0x06}, {0x3E,0x41,0x51,0x21,0x5E}, {0x7F,0x09,0x19,0x29,0x46}, {0x46,0x49,0x49,0x49,0x31},
    {0x01,0x01,0x7F,0x01,0x01}, {0x3F,0x40,0x40,0x40,0x3F}, {0x1F,0x20,0x40,0x20,0x1F}, {0x3F,0x40,0x38,0x40,0x3F},
    {0x63,0x14,0x08,0x14,0x63}, {0x07,0x08,0x70,0x08,0x07}, {0x61,0x51,0x49,0x45,0x43}, {0x00,0x7F,0x41,0x41,0x00},
    {0x02,0x04,0x08,0x10,0x20}, {0x00,0x41,0x41,0x7F,0x00}, {0x04,0x02,0x01,0x02,0x04}, {0x40,0x40,0x40,0x40,0x40},
    {0x00,0x01,0x02,0x04,0x00}, {0x20,0x54,0x54,0x54,0x78}, {0x7F,0x48,0x44,0x44,0x38}, {0x38,0x44,0x44,0x44,0x20},
    {0x38,0x44,0x44,0x48,0x7F}, {0x38,0x54,0x54,0x54,0x18}, {0x08,0x7E,0x09,0x01,0x02}, {0x0C,0x52,0x52,0x52,0x3E},
    {0x7F,0x08,0x04,0x04,0x78}, {0x00,0x44,0x7D,0x40,0x00}, {0x20,0x40,0x44,0x3D,0x00}, {0x7F,0x10,0x28,0x44,0x00},
    {0x00,0x41,0x7F,0x40,0x00}, {0x7C,0x04,0x18,0x04,0x78}, {0x7C,0x08,0x04,0x04,0x78}, {0x38,0x44,0x44,0x44,0x38},
    {0x7C,0x14,0x14,0x14,0x08}, {0x08,0x14,0x14,0x18,0x7C}, {0x7C,0x08,0x04,0x04,0x08}, {0x48,0x54,0x54,0x54,0x20},
    {0x04,0x3F,0x44,0x40,0x20}, {0x3C,0x40,0x40,0x20,0x7C}, {0x1C,0x20,0x40,0x20,0x1C}, {0x3C,0x40,0x30,0x40,0x3C},
    {0x44,0x28,0x10,0x28,0x44}, {0x0C,0x50,0x50,0x50,0x3C}, {0x44,0x64,0x54,0x4C,0x44}, {0x00,0x08,0x36,0x41,0x00},
    {0x00,0x00,0x7F,0x00,0x00}, {0x00,0x41,0x36,0x08,0x00}, {0x10,0x08,0x08,0x10,0x08},
};

static void oled_cmds(const uint8_t *c, int n)
{
    i2c_write(OLED_WR, I2C_CMD_START);
    i2c_write(0x00, 0);
    for (int i = 0; i < n; i++)
        i2c_write(c[i], (i == n - 1) ? I2C_CMD_STOP : 0);
}

__attribute__((noinline)) static void oled_row(uint32_t row, const char *s)
{
    if (!oled_ok)
        return;
    uint8_t win[6] = {0x21, 0, 127, 0x22, (uint8_t)row, (uint8_t)row};
    oled_cmds(win, 6);
    i2c_write(OLED_WR, I2C_CMD_START);
    i2c_write(0x40, 0);
    for (int i = 0; i < 21; i++) {
        char c = *s ? *s++ : ' ';
        const uint8_t *f = font5x7[(c < ' ' || c > '~') ? '?' - ' ' : c - ' '];
        for (int k = 0; k < 5; k++)
            i2c_write(f[k], 0);
        i2c_write(0, 0);
    }
    i2c_write(0, 0);
    i2c_write(0, I2C_CMD_STOP);
}

static void oled_init(void)
{
    static const uint8_t seq[] = {
        0xAE, 0xD5, 0x80, 0xA8, 0x3F, 0xD3, 0x00, 0x40, 0x8D, 0x14,
        0x20, 0x00, 0xA1, 0xC8, 0xDA, 0x12, 0x81, 0xCF, 0xD9, 0xF1,
        0xDB, 0x40, 0xA4, 0xA6, 0xAF,
    };
#ifdef I2C_FAST
    I2C_PRESCALE = 4;
#endif
    I2C_CTRL = 1;
    oled_ok = i2c_probe(OLED_WR);
    if (!oled_ok)
        return;
    oled_cmds(seq, (int)sizeof seq);
    for (uint32_t r = 0; r < 8; r++)
        oled_row(r, "");
}

static int timer_test(void)
{
    uint32_t t0 = ticks;
    delay_ms(5000u / TICK_HZ);
    uint32_t n = ticks - t0;
    char buf[17];
    char *p = str_cpy(buf, (n >= 4 && n <= 6) ? "TIMER PASS " : "TIMER FAIL ");
    p = str_dec(p, n, 1);
    str_cpy(p, " irq");
    report(buf);
    return (n >= 4 && n <= 6) ? R_PASS : R_FAIL;
}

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
        str_cpy(p, "SW7=LB");
    } else {
        str_cpy(p, "ALL");
    }
    report(buf);
    gpio_update(GP_LED_TEST, 0);
}

#pragma GCC push_options
#pragma GCC optimize("Os", "no-tree-loop-distribute-patterns")

#define SCRATCH_WORDS 16
static uint32_t scratch[SCRATCH_WORDS];
#define SCRATCH_LO    ((uint32_t)scratch)
#define SCRATCH_HI    ((uint32_t)(scratch + SCRATCH_WORDS))
static uint32_t code[8];
static uint32_t base_cycles;
static char l0[40], l1[40];

#define X_RD   12u
#define X_RS1  10u
#define X_RS2  11u
#define CSRR_T0  0xB00022F3u
#define CSRR_T1  0xB0002373u
#define RET      0x00008067u
#define NOP      0x00000013u

enum { F_R, F_I, F_SH, F_LD, F_ST, F_BR, F_LUI, F_AUIPC, F_JAL, F_JALR, F_CSR, F_CSRI, F_SYS, F_NO };
enum { D_S, D_U, D_H };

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
    {"csrr", F_CSR, 2, 1, D_H},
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

static int word_eq(const char *p, int n, const char *s)
{
    for (int i = 0; i < n; i++)
        if (p[i] != s[i])
            return 0;
    return s[n] == 0;
}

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

__attribute__((noinline)) static uint32_t run_code(uint32_t x0, uint32_t x1, uint32_t *cyc)
{
    register uint32_t a0 __asm__("a0") = x0;
    register uint32_t a1 __asm__("a1") = x1;
    register uint32_t a2 __asm__("a2") = 0;
    register uint32_t t0 __asm__("t0");
    register uint32_t t1 __asm__("t1");
    uint32_t mstatus = csr_read(mstatus);
    csr_clear(mstatus, MSTATUS_MIE);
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
    uart_puts("one RV32IM insn (rs1=a0 rs2=a1 rd=a2), e.g.\n"
              "  add 5 3 | addi 5 -3 | slli 1 4 | lui 0x12345 | beq 7 7 | jal | ecall\n"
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
    char *q;

    n = parse_word(&p, &w);
    if (!n) {
        if (*w == '?') {
            calc_help();
            return;
        }
        if (!parse_num(&p, &a))
            goto bad;
        k = parse_sym(&p);
        if (k < 0) {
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
        uart_puts("  not run here\n");
        return;
    }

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

            if ((fmt == F_CSRI && a > 31) || (csr != 0x340u && (a != 0 || insns[k].f3 == 1 || insns[k].f3 == 5)))
                goto range;
        }
    }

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
    case F_BR:
        word = enc_b(16, insns[k].f3);
        code[4] = RET;
        code[5] = CSRR_T1;
        code[6] = enc_i(1, 0, 0, X_RD, 0x13u);
        code[7] = RET;
        break;
    case F_JAL:
        word = (8u << 20) | (X_RD << 7) | 0x6Fu;
        code[2] = NOP;
        code[3] = CSRR_T1;
        code[4] = RET;
        break;
    default:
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
    uart_puts("  bad: imm range, store outside scratch, CSR write\n");
}

static void calc_base(void)
{
    code[0] = CSRR_T0;
    code[1] = CSRR_T1;
    code[2] = RET;
    run_code(0, 0, &base_cycles);
}

static int read_line(char *b, int max, void (*poll)(void));

#define N_USER 10
static char user_prog[N_USER][18];
static int n_user;

static void prog_set(void)
{
    uart_puts("\nlist for KEY1 (max 10), empty line ends\n");
    for (n_user = 0; n_user < N_USER; n_user++) {
        uart_puts("p> ");
        if (!read_line(user_prog[n_user], 17, 0))
            break;
    }
    uart_puts(n_user ? "ok\n" : "built-in list\n");
}

static const char *const prog[] = {
    "addi 5 -3", "add 7 8", "sub 5 9", "mul 12 5", "div -7 2", "rem -7 2", "slli 1 4",
    "lui 0x12345", "beq 7 7", "sw S 0x55", "lw S", "lw 0x10005008", "div 100 0", "lw 0x20000000",
};
#define N_PROG ((int)(sizeof prog / sizeof prog[0]))

static void auto_run(void)
{
    static char hist[6][22];
    char line[24], buf[22];

    calc_base();
    for (int r = 0; r < 6; r++)
        hist[r][0] = 0;
    oled_row(0, "AUTO RUN  KEY1=stop");
    uart_puts("\n--- auto-run, KEY1 stops\n");
    sw_events &= ~EV_KEY1;
    int n_run = n_user ? n_user : N_PROG;
    for (int i = 0; i < n_run; i++) {
        if (sw_events & EV_KEY1) {
            uart_puts("stopped\n");
            break;
        }
        const char *src = n_user ? user_prog[i] : prog[i];
        char *p = line;
        while (*src) {
            if (*src == 'S') {
                p = str_hex8(str_cpy(p, "0x"), SCRATCH_LO);
                src++;
            } else {
                *p++ = *src++;
            }
        }
        *p = 0;
        uart_puts("auto> ");
        uart_puts(line);
        uart_puts("\n");
        calc_line(line);

        char *q = str_cpy(buf, "Step ");
        q = str_dec(q, (uint32_t)i + 1u, 1);
        *q++ = '/';
        str_dec(q, (uint32_t)n_run, 1);
        oled_row(1, buf);
        for (int r = 0; r < 4; r++)
            str_cpy(hist[r], hist[r + 2]);
        str_cpy(hist[4], n_user ? user_prog[i] : prog[i]);
        str_cpy(str_cpy(hist[5], "  "), l1);
        for (int r = 0; r < 6; r++)
            oled_row((uint32_t)r + 2u, hist[r]);
        delay_ms(2u * PAUSE_MS);
    }
    sw_events &= ~EV_KEY1;
    uart_puts("--- auto-run done\n");
}

static char rx_last;

static int read_line(char *b, int max, void (*poll)(void))
{
    int n = 0;
    for (;;) {
        while (UART_STATUS & UART_ST_RX_EMPTY)
            if (poll)
                poll();
        char c = (char)UART_RXDATA;
        char prev = rx_last;
        rx_last = c;
        if (c == '\r' || c == '\n') {
            if (!n && (prev == 1 || (c == '\n' && prev == '\r')))
                continue;
            break;
        }
        if ((c == 0x08 || c == 0x7F) && n) {
            n--;
            uart_puts("\b \b");
        } else if (c >= ' ' && c <= '~' && n < max) {
            b[n++] = c;
            uart_putc(c);
        }
    }
    b[n] = 0;
    uart_puts("\n");
    return n;
}

static int calc_last_op;

static void calc_poll(void)
{
    int op = sw_op();
    if (op != calc_last_op) {
        calc_last_op = op;
        uart_puts("[SW3..SW1 -> ");
        uart_puts(insns[op].n);
        uart_puts("]\n");
        lcd_line(1, insns[op].n);
    }
}

__attribute__((noinline)) static void calc_mode(void)
{
    char line[41];

    if (loopback_on()) {
        uart_puts("\nneeds SW7 = 0\n");
        return;
    }
    calc_base();
    lcd_line(0, "RV32IM INSN MODE");
    lcd_line(1, "type on the PC");
    uart_puts("\n");
    calc_help();
    calc_last_op = sw_op();
    for (;;) {
        uart_puts("calc> ");
        if (!read_line(line, 40, calc_poll))
            continue;
        if ((line[0] == 'q' || line[0] == 'Q') && line[1] == 0)
            break;
        calc_line(line);
    }
    uart_puts("left instruction mode\n");
    sw_events = 0;
}
#pragma GCC pop_options

static char status_line[17];

static void show_status(uint32_t sec, int full)
{
    char buf[22], tim[10], tmp[12], *p;
    int rok = rtc_read();
    int t = max_read();

    p = str_bcd(tim, rtc[2] & 0x3Fu, ':');
    p = str_bcd(p, rtc[1], ':');
    str_bcd(p, rtc[0] & 0x7Fu, 0);
    if (t == 0)
        str_cpy(str_temp(tmp), "C");
    else
        str_cpy(tmp, t > 0 ? "TC open" : "no TC");

    if (!rok && t < 0) {
        p = str_cpy(status_line, "RISC-V SoC ");
        str_cpy(str_dec(p, sec % 10000u, 4), "s");
    } else {
        p = str_cpy(status_line, rok ? tim : "--:--:--");
        *p++ = ' ';
        str_cpy(p, tmp);
    }
    lcd_line(0, status_line);
    if (!oled_ok)
        return;
    if (full) {
        oled_row(0, "RISC-V SoC  DE2-115");
        oled_row(1, "");
        oled_row(5, "");
        oled_row(7, "KEY1: auto-run");
    }
    str_cpy(str_cpy(buf, "Time  "), rok ? tim : "no RTC");
    oled_row(2, buf);
    p = str_cpy(buf, "Date  ");
    p = str_bcd(p, rtc[4], '/');
    p = str_bcd(p, rtc[5], '/');
    str_bcd(str_cpy(p, "20"), rtc[6], 0);
    oled_row(3, rok ? buf : "");
    str_cpy(str_cpy(buf, "Temp  "), tmp);
    oled_row(4, buf);
    str_cpy(str_cpy(buf, "Test  "), summary);
    oled_row(6, buf);
}

static void rtc_set(void)
{
    char t[24], d[12];
    int n = 0;
    uart_puts("\nset RTC, type hhmmss ddmmyy: ");
    read_line(t, 23, 0);
    for (char *c = t; *c; c++)
        if (*c >= '0' && *c <= '9' && n < 12)
            d[n++] = (char)(*c - '0');
    if (n != 12) {
        uart_puts("\nneed 12 digits\n");
        return;
    }
    uint8_t v[7];
    v[0] = (uint8_t)((d[4] << 4) | d[5]);
    v[1] = (uint8_t)((d[2] << 4) | d[3]);
    v[2] = (uint8_t)((d[0] << 4) | d[1]);
    v[3] = 1;
    v[4] = (uint8_t)((d[6] << 4) | d[7]);
    v[5] = (uint8_t)((d[8] << 4) | d[9]);
    v[6] = (uint8_t)((d[10] << 4) | d[11]);
    rtc_write(v);
    uart_puts("\nRTC set\n");
}

static void help(void)
{
    uart_puts("? help, ! self-test, @ status, c insn mode, a auto-run, p set list, t set RTC\n"
              "SW7 loopback, SW0 self-test, KEY1 auto-run, SW1..SW5 GPIO IRQ\n");
}

int main(void)
{
    uint32_t last_st = 0xFFFFFFFFu;
    char typed[17];
    int ntyped = 0;
    char buf[17];

    uart_init(433);
    uart_puts("\n=== RISC-V SoC on DE2-115 ===\n");
    help();

    gpio_shadow = 0;
    GPIO_OUT = 0;
    GPIO_OE = 0xFF;
    GPIO_IS = 0xFF;
    GPIO_IE = 0x7F;
    IRQC_ENABLE = 1u << 3;

    TIMER_TCR = 0;
    TIMER_TDR1 = 0;
    TIMER_TDR0 = 0;
    timer_set_cmp(TICK_CYCLES);
    TIMER_TIER = 1;
    TIMER_TCR = 1;

    csr_set(mie, MIE_MTIE | MIE_MEIE);
    csr_set(mstatus, MSTATUS_MIE);

    oled_init();
    rtc_init();
    self_test();
    lcd_init();
    lcd_ready = 1;
    lcd_line(0, "RISC-V SoC");
    lcd_line(1, summary);
    int full = 1;
    sw_events = 0;

    for (;;) {
        uint32_t st = ticks / STATUS_TICKS;
        if (st != last_st) {
            last_st = st;
            show_status(ticks / TICK_HZ, full);
            full = 0;
        }
        if (sw_events) {
            csr_clear(mstatus, MSTATUS_MIE);
            uint32_t ev = sw_events;
            sw_events = 0;
            csr_set(mstatus, MSTATUS_MIE);
            for (uint32_t n = 1; n < 6; n++) {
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
            if (ev & EV_KEY1) {
                auto_run();
                lcd_line(1, summary);
                full = 1;
            }
        }
        if (!(UART_STATUS & UART_ST_RX_EMPTY)) {
            char c = (char)UART_RXDATA;
            rx_last = 1;
            if (loopback_on())
                continue;
            switch (c) {
            case '?': help(); break;
            case '!': self_test(); break;
            case '@':
                uart_puts("ticks=");
                uart_putdec(ticks);
                uart_puts("  ");
                uart_puts(status_line);
                uart_puts("\n");
                break;
            case 'a':
                auto_run();
                lcd_line(1, summary);
                full = 1;
                break;
            case 't': rtc_set(); break;
            case 'p': prog_set(); break;
            case 'c':
                calc_mode();
                ntyped = 0;
                last_st = 0xFFFFFFFFu;
                full = 1;
                lcd_line(1, summary);
                break;
            case '\r':
            case '\n':
                uart_puts("\n");
                ntyped = 0;
                break;
            default:
                uart_putc(c);
                if (c >= ' ' && c <= '~') {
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
