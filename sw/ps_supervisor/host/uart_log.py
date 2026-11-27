#!/usr/bin/env python3
"""uart_log.py TTY OUT [--summary]   - log the PS supervisor's UART (115200 8N1, stdlib only) with host time.
Each line in OUT: "<host_epoch_ms> <raw line>". The Zybo USB-UART is the second FTDI interface (usually
/dev/ttyUSB1; ttyUSB0 is JTAG). Read-only: never writes to the tty.
uart_log.py --summary OUT : parse SUP lines -> per-recovery table + checks (seq gaps, FAIL, img_ok, timing)."""
import os, sys, termios, time, re

def log(tty, out):
    fd = os.open(tty, os.O_RDONLY | os.O_NOCTTY)
    a = termios.tcgetattr(fd)
    a[0] = 0; a[1] = 0; a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL; a[3] = 0
    a[4] = a[5] = termios.B115200; a[6][termios.VMIN] = 1; a[6][termios.VTIME] = 0
    termios.tcsetattr(fd, termios.TCSANOW, a)
    buf = b""
    with open(out, "a", buffering=1) as f:
        while True:
            buf += os.read(fd, 256)
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                f.write("%d %s\n" % (int(time.time() * 1000), line.decode("ascii", "replace").rstrip("\r")))

def summary(path):
    ev = []; seq = None; gaps = 0
    for l in open(path):
        m = re.match(r"(\d+) SUP,(\d+),(\d+),(\w+)(.*)", l.strip())
        if not m: continue
        s = int(m.group(2))
        if seq is not None and s != seq + 1 and s != 1: gaps += 1
        seq = s
        kv = dict(x.split("=", 1) for x in m.group(5).strip(",").split(",") if "=" in x)
        ev.append((int(m.group(1)), int(m.group(3)), m.group(4), kv))
    boots = sum(1 for e in ev if e[2] == "BOOT")
    print("events=%d boots=%d seq_gaps=%d" % (len(ev), boots, gaps))
    cur = None; rows = []
    for host, t, name, kv in ev:
        if name == "ALARM": cur = {"t": t, "c": kv.get("c"), "irq": kv.get("irq"), "lead": kv.get("irq_lead_us"), "hbq": kv.get("hb_quiet_ms")}
        elif cur is not None and name == "CAUSE": cur["sf_src"] = kv.get("sf_src"); cur["capf"] = kv.get("capf")
        elif cur is not None and name == "PCAP" and "rc" in kv: cur["pcap_rc"] = kv["rc"]; cur["pcap_ms"] = kv.get("pcap_ms")
        elif cur is not None and name == "PCAP" and "img_ok" in kv: cur["img_ok"] = kv["img_ok"]
        elif cur is not None and name == "VERIFY": cur["ok"] = kv.get("ok"); cur["hb_back"] = kv.get("hb_back_ms")
        elif cur is not None and name in ("READY", "FAIL", "LATCHED"):
            cur["end"] = name; cur["ready_ms"] = kv.get("t_detect_to_ready_ms", "-"); rows.append(cur); cur = None
    print("cause    sf_src  irq lead_us hbq_ms img pcap_rc pcap_ms verify hb_back end    detect_to_ready_ms")
    for r in rows:
        print("%-8s %-7s %-3s %-7s %-6s %-3s %-7s %-7s %-6s %-7s %-6s %s" % tuple(str(r.get(k, "-")) for k in
              ("c", "sf_src", "irq", "lead", "hbq", "img_ok", "pcap_rc", "pcap_ms", "ok", "hb_back", "end", "ready_ms")))
    fails = [r for r in rows if r.get("end") != "READY"]
    print("recoveries=%d ready=%d not_ready=%d" % (len(rows), len(rows) - len(fails), len(fails)))

if __name__ == "__main__":
    if sys.argv[1] == "--summary": summary(sys.argv[2])
    else: log(sys.argv[1], sys.argv[2])
