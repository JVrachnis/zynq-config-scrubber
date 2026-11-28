#!/usr/bin/env python3
"""sem_events.py <semlist.tcl> [first] [last] - print one line per event: '<name> F W M [F W M ...]' (for sem_rb.sh event)"""
import re, sys
txt = open(sys.argv[1]).read()
body = re.search(r"set EVENTS \{\n(.*?)\n\}", txt, re.S).group(1).splitlines()
a = int(sys.argv[2]) if len(sys.argv) > 2 else 1
b = int(sys.argv[3]) if len(sys.argv) > 3 else len(body)
for i, line in enumerate(body, 1):
    if i < a or i > b: continue
    name = line.strip().lstrip("{").split()[0]
    ups = re.findall(r"\{(0x[0-9A-Fa-f]+) (\d+) (0x[0-9A-Fa-f]+)\}", line)
    print(i, name, " ".join(" ".join(u) for u in ups))
