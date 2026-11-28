# Evaluates the three r120_prod routed LUTs that drive golden_par_mem/col_mem_wr_sel_reg[2:0]
# (INITs and pin order from r120_prod_dcp_probe.txt) for every FAR column 0..63.
# Output: col:bank, "!(n)" where the netlist bank differs from the RTL's col/5.
# Result: columns 0..39 exact; 40..55 -> (col/5) mod 8 (bank 0..3 instead of 8..11).
L0 = 0x0830EF8EF3EF0830  # sel[0]: I0=c0 I1=c1 I2=c3 I3=c5 I4=c4 I5=c2
L1 = 0x38E33C38          # sel[1]: I0=c1 I1=c3 I2=c5 I3=c2 I4=c4
L2 = 0xB424              # sel[2]: I0=c3 I1=c5 I2=c4 I3=c2
b = lambda x, i: (x >> i) & 1
out = []
for c in range(64):
    cb = [b(c, i) for i in range(6)]   # c0 = FAR bit 7 ... c5 = FAR bit 12
    i0 = cb[0] | cb[1] << 1 | cb[3] << 2 | cb[5] << 3 | cb[4] << 4 | cb[2] << 5
    i1 = cb[1] | cb[3] << 1 | cb[5] << 2 | cb[2] << 3 | cb[4] << 4
    i2 = cb[3] | cb[5] << 1 | cb[4] << 2 | cb[2] << 3
    s = b(L0, i0) | b(L1, i1) << 1 | b(L2, i2) << 2
    out.append(f"{c}:{s}" + ("" if s == c // 5 else f"!({c // 5})"))
print(" ".join(out))
