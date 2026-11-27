#!/usr/bin/env python3
"""gen_audit_tb.py <core_tb.vhd> <audit_tb.vhd>

Derives the audit bench from sim/core_tb/core_tb.vhd (read-only input):
  * S_TB / G_TB / DYN_FRAME become top-level generics, plus SCEN and ECC_REAL
  * hold_correction is driven (hold_corr)
  * FRAME_ECC model: with ECC_REAL, word 50 bits [12:0] behave as the 7-series
    check bits (bit n<12 -> syndrome 2**n, bit 12 -> overall parity only)
  * every FDRI commit is audited against the bench golden image:
      AUDIT COMMIT idx=<f> before=<wrong bits before> after=<after> new=<bits
      that were right before and are wrong after>
    counters: worse_commits (new>0), noop_commits (frame rewritten unchanged
    while still wrong)
  * the stimulus process is replaced by the scenario selected with -gSCEN=n
The engine, the DUT hookup and the protocol model are otherwise untouched."""
import sys, re
src, dst = sys.argv[1], sys.argv[2]
s = open(src).read()
def rep(old, new, count=1):
    global s
    assert s.count(old) >= 1, "pattern not found: " + old[:60]
    s = s.replace(old, new, count)

rep("entity core_tb is end core_tb;",
    "entity audit_tb is\n  generic (SCEN : integer := 1; S_TB : integer := 2; G_TB : integer := 64;\n"
    "           DYN_FRAME : integer := 40; ECC_REAL : boolean := true);\nend audit_tb;")
rep("architecture tb of core_tb is", "architecture tb of audit_tb is")
rep("  constant DYN_FRAME : integer := 40;     -- mem index; FAR 0x84 (col1 minor 4)\n", "")
rep("  constant S_TB    : integer := 2;\n", "")
rep("  constant G_TB    : integer := 64;\n", "")
rep("  signal tb_hang  : std_logic := '0';",
    "  signal tb_hang  : std_logic := '0';\n"
    "  signal hold_corr : std_logic := '0';\n"
    "  signal worse_commits, noop_commits, good_commits : integer := 0;\n"
    "  signal dyn_req, dyn_ack : std_logic := '0';\n"
    "  function far_of(idx : integer) return integer is\n"
    "  begin\n    if idx < 36 then return idx; else return idx - 36 + 16#80#; end if;\n  end;")
rep("masked_frames => (0 => conv_std_logic_vector(COL1_BASE + 4, FAW),",
    "masked_frames => (0 => conv_std_logic_vector(far_of(DYN_FRAME), FAW),")
rep("      clk_free => clk, icap_idle => open,", "      hold_correction => hold_corr,\n      clk_free => clk, icap_idle => open,")
# faithful check-bit behaviour
rep("""            syn(11 downto 0) := syn(11 downto 0) xor
              (conv_std_logic_vector(enc_word(wi),7) & conv_std_logic_vector(bi,5));""",
"""            if ECC_REAL and wi = 50 and bi <= 12 then
              if bi < 12 then syn(bi) := not syn(bi); end if;   -- check bit n -> syndrome 2**n
            else
              syn(11 downto 0) := syn(11 downto 0) xor
                (conv_std_logic_vector(enc_word(wi),7) & conv_std_logic_vector(bi,5));
            end if;""")
rep("    variable syn       : std_logic_vector(12 downto 0);",
    "    variable syn       : std_logic_vector(12 downto 0);\n"
    "    variable a_before, a_after, a_new : integer;\n"
    "    variable aw, ad : std_logic_vector(31 downto 0);")
# dynamic-frame content change hook (LUTRAM-like: content moves, flags unchanged)
rep("      inj_ack <= '0';\n",
    "      inj_ack <= '0';\n      dyn_ack <= '0';\n"
    "      if dyn_req = '1' and dyn_ack = '0' then\n"
    "        mem(DYN_FRAME)(17) := mem(DYN_FRAME)(17) xor x\"00F00F00\";\n"
    "        mem(DYN_FRAME)(64) := mem(DYN_FRAME)(64) xor x\"0000A5A5\";\n"
    "        dyn_ack <= '1';\n"
    "        report \"ENGINE: dynamic frame content changed (16 bits)\";\n"
    "      end if;\n")
rep("""                if far2idx(far_reg) >= 0 then
                  for wi in 0 to WPF-1 loop
                    mem(far2idx(far_reg))(wi) := wf_buf(wi);
                  end loop;""",
"""                if far2idx(far_reg) >= 0 then
                  a_before := 0; a_after := 0; a_new := 0;
                  for wi in 0 to WPF-1 loop
                    ad := mem(far2idx(far_reg))(wi) xor golden(far2idx(far_reg))(wi);
                    aw := wf_buf(wi) xor golden(far2idx(far_reg))(wi);
                    for bi in 0 to BW-1 loop
                      if ad(bi) = '1' then a_before := a_before + 1; end if;
                      if aw(bi) = '1' then
                        a_after := a_after + 1;
                        if ad(bi) = '0' then a_new := a_new + 1; end if;
                      end if;
                    end loop;
                  end loop;
                  report "AUDIT COMMIT idx=" & integer'image(far2idx(far_reg))
                       & " before=" & integer'image(a_before) & " after=" & integer'image(a_after)
                       & " new=" & integer'image(a_new);
                  if a_new > 0 then
                    worse_commits <= worse_commits + 1;
                    report "AUDIT VIOLATION never-write-worse: frame idx " & integer'image(far2idx(far_reg))
                         & " written with " & integer'image(a_new) & " bits that were correct before";
                  elsif a_after = a_before and a_before > 0 then
                    noop_commits <= noop_commits + 1;
                  else
                    good_commits <= good_commits + 1;
                  end if;
                  for wi in 0 to WPF-1 loop
                    mem(far2idx(far_reg))(wi) := wf_buf(wi);
                  end loop;""")
# gated core clock (FREEZE_CLK model): both clocks toggle in the same delta
rep("  clk <= not clk after 5 ns when not sim_done else '0';",
    "  clkgen: process\n  begin\n    while not sim_done loop\n"
    "      clk <= '1'; if freeze_req = '0' then clk_core <= '1'; end if;\n      wait for 5 ns;\n"
    "      clk <= '0'; clk_core <= '0';\n      wait for 5 ns;\n    end loop;\n    wait;\n  end process;")
rep("      clk => clk, reset => reset,", "      clk => clk_core, reset => reset,")
rep("  signal hold_corr : std_logic := '0';",
    "  signal hold_corr : std_logic := '0';\n  signal clk_core : std_logic := '0';\n"
    "  signal freeze_req : std_logic := '0';\n  signal wr_toggle : std_logic := '0';")
rep("                  wr_idx := 0;\n                  st := WCOLLECT;",
    "                  wr_idx := 0;\n                  st := WCOLLECT;\n                  wr_toggle <= not wr_toggle;")
# drop the per-word DIFF spam
s = re.sub(r"                  for wi in 0 to WPF-1 loop\n                    diff := mem\(far2idx\(far_reg\)\)\(wi\) xor golden\(far2idx\(far_reg\)\)\(wi\);\n                    if diff /= conv_std_logic_vector\(0,BW\) then\n.*?end if;\n                  end loop;\n",
           "", s, count=1, flags=re.S)
# replace the stimulus process
i = s.index("  check: process")
stim = open(__file__.replace("gen_audit_tb.py", "audit_stim.vhd")).read()
s = s[:i] + stim
open(dst, "w").write(s)
print("wrote", dst)
