#!/usr/bin/env python3
"""s4g64 netlist structure around ICAPE2 (from pins.txt): what drives I[*], CSIB, RDWRB; what sits two levels
before the I-bus registers; which scrubber nets cross FAR column 42 (INT_L_X18) per half; ICAP INT tiles."""
import re, collections
D = "/tmp/offline_1123/s4"
drv = {}; cellref = {}; cin = collections.defaultdict(list)
for l in open(f"{D}/pins.txt"):
    p = l.split()
    if len(p) < 4: continue
    pin, d, ref, net = p[0], p[1], p[2], p[3]
    cell = pin.rsplit("/", 1)[0]; cellref[cell] = ref
    if d == "OUT": drv[net] = pin
    else: cin[cell].append((pin.rsplit("/", 1)[1], net))
short = lambda s: s.replace("scrubber_injection_i/scrubber_wrapper_0/inst/", "")
icap = [c for c in cellref if c.endswith("ICAPE2_inst")][0]
print("## ICAPE2 inputs: driver cell (type)")
pre = collections.Counter(); icapnets = set()
for pin, net in sorted(cin[icap]):
    d = drv.get(net, "const"); dc = d.rsplit("/", 1)[0]; icapnets.add(net)
    if pin in ("CSIB", "RDWRB", "CLK", "I[0]", "I[31]"): print(f"   {pin:6} <- {short(d)} ({cellref.get(dc)})")
    if pin.startswith("I["):
        for ip, n2 in cin.get(dc, []):
            if ip == "D":
                lut = drv.get(n2, "const").rsplit("/", 1)[0]
                for lp, n3 in cin.get(lut, []):
                    c3 = drv.get(n3, "const").rsplit("/", 1)[0]
                    pre[(re.sub(r"\[\d+\]|_\d+$|\d+$", "*", short(c3)), cellref.get(c3))] += 1
print("## fan-in two levels before the I-bus registers (driver cell pattern, type): count")
for k, v in pre.most_common(20): print(f"   {v:3d}  {k}")
mod = lambda n: "/".join(short(n).split("/")[:2])
cross = {0: collections.Counter(), 1: collections.Counter()}; net = None; seen = set(); typ = ""
icaptiles = collections.Counter()
for l in open(f"{D}/net_pips.txt"):
    if l.startswith("NET"): net = l.split()[1]; typ = l.split()[2]; continue
    if net in icapnets and typ == "SIGNAL":
        m = re.match(r"P (INT_[LR]_X\d+)Y(\d+)/", l)
        if m: icaptiles[m.group(1)] += 1
    m = re.match(r"P INT_L_X18Y(\d+)/", l)
    if m and typ == "SIGNAL":
        h = 1 if int(m.group(1)) < 50 else 0
        if (net, h) not in seen: seen.add((net, h)); cross[h][mod(net)] += 1
print("## INT columns used by the nets on ICAPE2 input pins (pip count per INT column):", dict(icaptiles.most_common()))
for h in (1, 0):
    print(f"## s4g64 signal nets with >=1 pip in INT_L_X18 ({'bottom, FAR 0x4015xx' if h else 'top, FAR 0x0015xx'}): {sum(cross[h].values())}")
    for k, v in cross[h].most_common(10): print(f"   {v:4d}  {k}")
