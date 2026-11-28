#!/bin/bash
# Exhaustive gate-level check of the div_repro netlists (codes 0..59, expected a/5).
#   ./div_repro_check.sh <unisim dir>      (run after div_repro.tcl)
cd "$(dirname "$0")"
US=$(readlink -f "$1")
cat > div_repro_tb.vhd <<'EOF'
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity div_repro_tb is end entity;
architecture tb of div_repro_tb is
  signal clk : std_logic := '0'; signal a : std_logic_vector(5 downto 0) := (others => '0');
  signal q, r : std_logic_vector(3 downto 0);
begin
  dut : entity work.div_repro port map (clk => clk, a => a, q => q, r => r);
  process
    variable bad : integer := 0; variable first : integer := -1;
  begin
    for c in 0 to 59 loop
      a <= std_logic_vector(to_unsigned(c, 6)); wait for 5 ns; clk <= '1'; wait for 5 ns; clk <= '0';
      if to_integer(unsigned(q)) /= c/5 then bad := bad + 1; if first < 0 then first := c; end if; end if;
    end loop;
    report "DIVCHECK wrong codes: " & integer'image(bad) & " of 60, first wrong code " & integer'image(first) &
           " (q there = " & integer'image(to_integer(unsigned(q))) & " at the last code)" severity note;
    wait;
  end process;
end architecture;
EOF
for v in 0 1 2 3 4 5 6 7 8 9 10 11; do
  W=work_V$v; rm -rf $W; mkdir -p $W
  F="--std=08 -fsynopsys -frelaxed --work=work --workdir=$W -P$US"
  ghdl -a $F div_repro_V${v}_nl.vhd div_repro_tb.vhd 2>/dev/null && ghdl -e $F div_repro_tb 2>/dev/null &&
    echo "V$v: $(ghdl -r $F div_repro_tb --ieee-asserts=disable 2>&1 | grep -o 'DIVCHECK.*')"
done
