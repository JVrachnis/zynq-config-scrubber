#!/usr/bin/env python3
"""Bitstream-level net tracer (no netlist needed): decode every enabled INT pip of a build from its .bit,
build routing nodes from prjxray tileconn, and follow a wire back to its driving site pin and forward
to its sink site pins.  Used for the builds that have no routed checkpoint (prod, test); validated
against Vivado's own pip list on s4g64 (validate.py).

  T = Tracer("prod");  T.net_of("INT_L_X16Y32", "WW4BEG2")  -> (driver site pins, sink site pins, pips)
"""
import json, os, sys, collections, pickle
from bitdec import Db, load, DBROOT, BUILDS

class Graph:
    """device graph: wire -> node (union-find over tileconn), always-on pips of non-INT tiles, site pins"""
    def __init__(self, db):
        self.db = db; tg = db.tg
        self.parent = {}
        bygrid = {(t["grid_x"], t["grid_y"]): n for n, t in tg.items()}
        bytype = collections.defaultdict(list)
        for n, t in tg.items(): bytype[t["type"]].append(n)
        for rule in json.load(open(f"{DBROOT}/xc7z010/tileconn.json")):
            ta, tb = rule["tile_types"]; dx, dy = rule["grid_deltas"]
            for a in bytype.get(ta, []):
                b = bygrid.get((tg[a]["grid_x"] + dx, tg[a]["grid_y"] + dy))
                if b is None or tg[b]["type"] != tb: continue
                for wa, wb in rule["wire_pairs"]:
                    self.union((a, wa), (b, wb))
        # always-on (non-configurable, non-pseudo) pips and site pins, per tile type
        self.fixed = {}      # type -> [(src, dst)]
        self.sitepins = {}   # type -> {wire: "SITEPREFIX_rel/PIN"}
        for ty in bytype:
            fn = f"{DBROOT}/tile_type_{ty}.json"
            if not os.path.exists(fn): continue
            j = json.load(open(fn))
            cfg = {tuple(f.split(".")[1:3]) for f, _ in db.segbits(ty)}       # (dst, src) with config bits
            fx = []
            for name, p in j["pips"].items():
                if p.get("is_pseudo") in ("1", 1): continue
                if ty in ("INT_L", "INT_R"): break
                if (p["dst_wire"], p["src_wire"]) in cfg: continue
                fx.append((p["src_wire"], p["dst_wire"]))
            if ty in ("INT_L", "INT_R"):         # bit-less pass-through pips (BYP_ALT->BYP_BOUNCE, FAN_ALT->FAN_BOUNCE ...)
                for line in open(f"{DBROOT}/ppips_{ty.lower()}.db"):
                    p = line.split()
                    if len(p) == 2 and p[1] == "always":
                        _, dst, src = p[0].split("."); fx.append((src, dst))
            self.fixed[ty] = fx
            sp = {}
            for s in j["sites"]:
                for pin, d in s["site_pins"].items():
                    if d and d.get("wire"): sp[d["wire"]] = f'{s["prefix"]}_{s["name"]}/{pin}'
            self.sitepins[ty] = sp
        self.bytype = bytype
    def find(self, x):
        p = self.parent
        r = x
        while p.get(r, r) != r: r = p[r]
        while p.get(x, x) != r: p[x], x = r, p[x]
        return r
    def union(self, a, b):
        ra, rb = self.find(a), self.find(b)
        if ra != rb: self.parent[ra] = rb

class Tracer:
    def __init__(self, build, graph=None, db=None):
        self.db = db or Db(); self.g = graph or Graph(self.db); self.build = build
        self.fr = load(build)
        g = self.g; tg = self.db.tg
        self.drv = collections.defaultdict(list)    # node -> [(src node, pip string)]
        self.lod = collections.defaultdict(list)
        self.pins = collections.defaultdict(list)   # node -> ["TILE:SITE/PIN"]
        self.intpips = set()
        for ty, tiles in g.bytype.items():
            for t in tiles:
                if ty in ("INT_L", "INT_R"):
                    for f in self.db.features(t, self.fr):
                        _, dst, src = f.split(".")
                        self._add(t, src, dst, f"{t}/{ty}.{src}->>{dst}"); self.intpips.add((t, src, dst))
                for src, dst in g.fixed.get(ty, []):
                    self._add(t, src, dst, None)
                for w, sp in g.sitepins.get(ty, {}).items():
                    self.pins[g.find((t, w))].append(f"{t}:{sp}")
    def _add(self, t, src, dst, name):
        a, b = self.g.find((t, src)), self.g.find((t, dst))
        self.drv[b].append((a, name)); self.lod[a].append((b, name))
    def net_of(self, tile, wire):
        """whole routed tree containing tile/wire: (source pins, sink pins, int pips, n_roots)"""
        start = self.g.find((tile, wire))
        # go up to the root(s)
        roots, seen, st = set(), {start}, [start]
        while st:
            n = st.pop(); ups = self.drv.get(n, [])
            if not ups: roots.add(n)
            for a, _ in ups:
                if a not in seen: seen.add(a); st.append(a)
        nodes, pips, st = set(roots), [], list(roots)
        while st:
            n = st.pop()
            for b, name in self.lod.get(n, []):
                if name: pips.append(name)
                if b not in nodes: nodes.add(b); st.append(b)
        src = sorted({p for r in roots for p in self.pins.get(r, [])})
        snk = sorted({p for n in nodes - roots for p in self.pins.get(n, [])})
        return src, snk, sorted(set(pips)), len(roots)
    def downstream(self, tile, wire):
        """sink pins reachable from tile/wire only (the sub-tree below this wire)"""
        start = self.g.find((tile, wire)); nodes, st = {start}, [start]
        while st:
            n = st.pop()
            for b, _ in self.lod.get(n, []):
                if b not in nodes: nodes.add(b); st.append(b)
        return sorted({p for n in nodes for p in self.pins.get(n, [])})

_G = None
def tracer(build):
    global _G
    db = Db()
    if _G is None: _G = Graph(db)
    return Tracer(build, _G, db)

if __name__ == "__main__":
    build, tile, wire = sys.argv[1:4]
    T = tracer(build)
    src, snk, pips, nr = T.net_of(tile, wire)
    print("roots:", nr, "\nSOURCE:", src, "\nSINKS:", *snk, sep="\n  ")
    print("SUBTREE below", tile, wire, ":", *T.downstream(tile, wire), sep="\n  ")
    print(len(pips), "INT pips")
