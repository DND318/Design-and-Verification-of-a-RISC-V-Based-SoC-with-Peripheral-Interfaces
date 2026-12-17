#!/usr/bin/env python3
"""Bug injection: apply one mutant at a time to the RTL, run the block tests, report who detects it.

Usage (from sim/):  python3 ../scripts/sva_mutants.py [--set injected|protocol|all] [--only ID ...] [--flow tb|uvm]
--flow tb  (Verilator): TB = the class testbench reports a failure      -> sim/report/sva_mutants.md
--flow uvm (XSim): only mutants of axi_lite_to_apb.v, UVM = the bridge UVM testbench
           (scoreboard, monitors, responder, driver time-outs) reports an error -> sim/report/uvm_mutants.md
SVA = at least one AMBA assertion fires (lines "SVA: [...]")
The RTL file is restored after every run.
"""
import argparse, glob, os, re, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SIM = os.path.join(ROOT, "sim")
REPORT = os.path.join(SIM, "report")

# (id, set, block, file, original, mutated, description)
MUTANTS = [
    ("UART-B1", "injected", "uart", "rtl/uart/uart_tx.v",
     "(^data_i) ^ parity_i[1]", "(^data_i) ^ parity_i[0]", "parity uses the wrong CTRL bit"),
    ("UART-B2", "injected", "uart", "rtl/uart/uart_rx.v",
     "if (cnt_q >= (half)) begin", "if (cnt_q >= (half >> 1)) begin", "start bit checked at a quarter bit"),
    ("TIMER-B1", "injected", "timer", "rtl/timer/timer_apb.v",
     "cmp_q      <= {64{1'b1}};", "cmp_q      <= 64'd0;", "TCMP reset value 0 instead of all ones"),
    ("TIMER-B2", "injected", "timer", "rtl/timer/timer_apb.v",
     "(presc_q >= presc_max)", "(presc_q > presc_max)", "prescaler off by one"),
    ("GPIO-B1", "injected", "gpio", "rtl/gpio/gpio_apb.v",
     "if (wr_is) is_d = is_d & ~pwdata_i[7:0];", "if (wr_is) is_d = 8'd0;", "W1C clears all bits"),
    ("GPIO-B2", "injected", "gpio", "rtl/gpio/gpio_apb.v",
     "wire [7:0] rise = in_sync & ~in_prev_q;", "wire [7:0] rise = ~in_sync & in_prev_q;", "falling edge detected as rising"),
    ("SPI-B1", "injected", "spi", "rtl/spi/spi_engine.v",
     "if (lsb_q) rx_sh_d = {miso_sync, rx_sh_q[7:1]};", "if (lsb_q) rx_sh_d = {rx_sh_q[6:0], miso_sync};", "RX shift direction for LSB first"),
    ("SPI-B2", "injected", "spi", "rtl/spi/spi_apb.v",
     "if (eng_done && tx_empty) isr_d[0] = 1'b1;", "if (eng_done)                  isr_d[0] = 1'b1;", "ISR.done on every frame"),
    ("I2C-B1", "injected", "i2c", "rtl/i2c/i2c_engine.v",
     "sda_oe_d = read_q & ~nack_q;", "sda_oe_d = read_q & nack_q;", "ACK/NACK inverted on read"),
    ("IRQC-B1", "injected", "irqc", "rtl/irqc/irqc_apb.v",
     "assign irq_meip_o = |status;", "assign irq_meip_o = |pending;", "meip ignores IRQ_ENABLE"),
    ("BUS-B1", "injected", "bus", "rtl/bus/axi_lite_xbar_1x2.v",
     "if (addr[31:14] == 18'd0)          decode = T_SRAM;", "if (addr[31:14] <= 18'd1)          decode = T_SRAM;", "SRAM window decoded twice as large"),
    ("BUS-B2", "injected", "bus", "rtl/bus/axi_lite_to_apb.v",
     "  wire start_wr = (state_q == S_IDLE) && s_awvalid_i && s_wvalid_i;\n  wire start_rd = (state_q == S_IDLE) && !start_wr && s_arvalid_i;",
     "  wire start_rd = (state_q == S_IDLE) && s_arvalid_i;\n  wire start_wr = (state_q == S_IDLE) && !start_rd && s_awvalid_i && s_wvalid_i;",
     "bridge gives read priority over write"),

    ("P01", "protocol", "bus", "rtl/bus/axi_lite_to_apb.v",
     "assign penable_o = (state_q == S_ACCESS);", "assign penable_o = apb_active;", "PENABLE already High in SETUP"),
    ("P02", "protocol", "bus", "rtl/bus/axi_lite_to_apb.v",
     "if (cur_ready) begin", "if (1'b1) begin", "bridge ignores PREADY (no wait states)"),
    ("P03", "protocol", "bus", "rtl/bus/axi_lite_to_apb.v",
     "wdata_q <= 32'd0;\n            strb_q  <= 4'd0;", "wdata_q <= 32'd0;\n            strb_q  <= 4'hF;", "PSTRB not zero on reads"),
    ("P04", "protocol", "bus", "rtl/bus/axi_lite_to_apb.v",
     "assign pwdata_o  = wdata_q;", "assign pwdata_o  = s_wdata_i;", "PWDATA taken from the AXI W channel, not held"),
    ("P05", "protocol", "bus", "rtl/bus/axi_lite_to_apb.v",
     "assign s_bvalid_o  = (state_q == S_BRESP);", "assign s_bvalid_o  = (state_q == S_BRESP) || (write_q && state_q == S_ACCESS);",
     "BVALID already during the APB ACCESS"),
    ("P06", "protocol", "bus", "rtl/bus/axi_lite_to_apb.v",
     "S_RRESP: if (s_rready_i) state_q <= S_IDLE;", "S_RRESP: state_q <= S_IDLE;", "RVALID dropped without RREADY"),
    ("P07", "protocol", "bus", "rtl/bus/axi_lite_to_apb.v",
     "assign psel_o    = apb_active ? (16'd1 << slot_q) : 16'd0;",
     "assign psel_o    = apb_active ? ((16'd1 << slot_q) | 16'd1) : 16'd0;", "PSEL0 also High on every transfer"),
    ("P08", "protocol", "bus", "rtl/bus/axi_lite_to_apb.v",
     "assign s_rresp_o   = err_q ? RESP_SLVERR : RESP_OKAY;", "assign s_rresp_o   = err_q ? RESP_SLVERR : 2'b01;", "EXOKAY instead of OKAY on reads"),
    ("P09", "protocol", "bus", "rtl/mem/axi_lite_sram.v",
     ".en_i    (do_wr || do_rd),", ".en_i    (1'b1),", "SRAM read data not held until RREADY"),
    ("P10", "protocol", "bus", "rtl/bus/axi_lite_xbar_1x2.v",
     "(w_act_q || aw_hs) && (w_done_q || w_hs) && !err_b_q", "(w_act_q || aw_hs) && !err_b_q", "DECERR BVALID before the W handshake"),
    ("P11", "protocol", "bus", "rtl/bus/axi_lite_master.v",
     "if (aw_pend_q && m_awready_i) aw_pend_q <= 1'b0;", "if (aw_pend_q) aw_pend_q <= 1'b0;", "AWVALID dropped before AWREADY"),
    ("P12", "protocol", "bus", "rtl/bus/axi_lite_master.v",
     "if (ar_pend_q && m_arready_i) ar_pend_q <= 1'b0;", "if (ar_pend_q) ar_pend_q <= 1'b0;", "ARVALID dropped before ARREADY"),
    ("P13", "protocol", "bus", "rtl/bus/axi_lite_master.v",
     "assign m_bready_o  = (state_q == S_WR);", "assign m_bready_o  = (state_q == S_WR) && !aw_pend_q && !w_pend_q;",
     "BREADY only after both handshakes (legal)"),
]


def detect(block):
    tb, sva, failed = False, set(), []
    for log in sorted(glob.glob(os.path.join(REPORT, "sim_%s_*.log" % block))):
        txt = open(log, errors="replace").read()
        name = os.path.basename(log)[len("sim_%s_" % block):-4]
        rules = set(re.findall(r"Assertion failed in \S*\.(\w+):", txt))
        tb_fail = ("TEST FAILED" in txt or re.search(r"^ERROR", txt, re.M) is not None
                   or "TEST PASSED" not in txt)
        if tb_fail:
            tb = True
            failed.append(name)
        sva |= rules
    return tb, sorted(sva), failed


def run(block):
    for log in glob.glob(os.path.join(REPORT, "sim_%s_*.log" % block)):
        os.remove(log)
    subprocess.run(["make", "tests", "TOP=" + block, "PLUSARGS=+verilator+error+limit+1000000"],
                   cwd=SIM, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return detect(block)


UVM_TESTS = ["bridge_smoke_test", "bridge_rand_test", "bridge_stress_test", "bridge_err_test"]
BRIDGE = "rtl/bus/axi_lite_to_apb.v"


def run_uvm(seed="1"):
    uvm, sva, failed = False, set(), []
    for t in UVM_TESTS:
        log = os.path.join(REPORT, "uvm_%s_%s.log" % (t, seed))
        if os.path.exists(log):
            os.remove(log)
        subprocess.run(["make", "uvm", "TOP=bridge", "TEST=" + t, "SEED=" + seed],
                       cwd=SIM, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        txt = open(log, errors="replace").read() if os.path.exists(log) else ""
        if "UVM_INFO" not in txt:
            sys.exit("no UVM run for %s (sim/report/uvm_%s_%s.log): source sim/project_env.bash, "
                     "check make uvm TOP=bridge TEST=%s" % (t, t, seed, t))
        sva |= set(m.strip() for m in re.findall(r"SVA: (\[[^\]]+\][^(\n]*)", txt))
        bad = ("TEST FAILED" in txt or "TEST PASSED" not in txt
               or re.search(r"UVM_(ERROR|FATAL) *: *[1-9]", txt) is not None)
        if bad:
            uvm = True
            failed.append(t)
    return uvm, sorted(sva), failed


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", default="all", choices=["injected", "protocol", "all"])
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--flow", default="tb", choices=["tb", "uvm"])
    a = ap.parse_args()
    tag = "TB" if a.flow == "tb" else "UVM"
    rows = []
    if a.flow == "uvm":
        uvm, sva, failed = run_uvm()
        if uvm or sva:
            sys.exit("clean RTL already fails (%s): fix the UVM run first" % ", ".join(failed + sva))
        print("clean RTL: %d UVM tests pass, no assertion failure" % len(UVM_TESTS), flush=True)
    for mid, mset, blk, f, old, new, desc in MUTANTS:
        if a.set != "all" and mset != a.set:
            continue
        if a.only and mid not in a.only:
            continue
        if a.flow == "uvm" and f != BRIDGE:
            continue
        path = os.path.join(ROOT, f)
        src = open(path).read()
        if src.count(old) != 1:
            print("%-8s SKIP: original text not found once in %s" % (mid, f))
            continue
        try:
            open(path, "w").write(src.replace(old, new))
            tb, sva, failed = run(blk) if a.flow == "tb" else run_uvm()
        finally:
            open(path, "w").write(src)
        rows.append((mid, blk, desc, tb, sva, failed))
        print("%-8s %-5s %s=%-3s SVA=%-3s %s" % (mid, blk, tag, "yes" if tb else "no", "yes" if sva else "no",
                                                "; ".join(sva)), flush=True)
    os.makedirs(REPORT, exist_ok=True)
    out = "sva_mutants.md" if a.flow == "tb" else "uvm_mutants.md"
    with open(os.path.join(REPORT, out), "w") as o:
        o.write("| ID | Block | Mutation | %s detects | SVA detects | Assertions | Failing tests |\n" % tag)
        o.write("|---|---|---|---|---|---|---|\n")
        for mid, blk, desc, tb, sva, failed in rows:
            o.write("| %s | %s | %s | %s | %s | %s | %s |\n" % (mid, blk, desc, "yes" if tb else "no",
                    "yes" if sva else "no", "; ".join(sva) or "-", ", ".join(failed) or "-"))
    print("table: sim/report/" + out)


if __name__ == "__main__":
    sys.exit(main())
