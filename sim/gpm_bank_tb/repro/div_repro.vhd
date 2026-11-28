-- div_repro.vhd - minimal standalone reproduction of the Vivado 2025.2 quotient mis-sizing
-- found in golden_parity_mem (BANK.md; Rev. 1.20c README section 4).
-- A 6-bit std_logic_vector (std_logic_unsigned.conv_integer) divided by 5 into a register of
-- subtype natural range 0 to 11. Correct hardware needs 4 quotient bits (codes 40..59 -> 8..11).
-- VARIANT:
--   0: q <= conv_integer(a)/5                     (quotient only, literal divisor)
--   1: as 0, target natural range 0 to 15
--   2: q <= to_integer(unsigned(a))/5             (numeric_std)
--   3: q <= table(conv_integer(a))                (the Rev. 1.20b fix: constant table)
--   4: q <= conv_integer(a)/5 AND r <= conv_integer(a) mod 5, r : natural range 0 to 4
--      (the golden_parity_mem form: quotient and remainder of the same operand, same process)
--   5: as 4 with the divisor a generic (DIV = 5), as in golden_parity_mem (frames_per_mem)
--   6: as 4 but r : natural range 0 to 15 (remainder register as wide as the quotient)
--   7: quotient only, generic divisor
--   8: as 4 but the remainder computed in a SEPARATE process
--   9: quotient only, generic divisor, target natural range 0 to 15
--  10: quotient only, generic divisor, numeric_std to_integer(unsigned(a))/DIV, target 0 to 11
--  11: quotient only, divisor a CONSTANT declared in the architecture (= 5)
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.numeric_std.all;

entity div_repro is
  generic (VARIANT : integer := 0; DIV : integer := 5);
  port (clk : in std_logic;
        a   : in std_logic_vector(5 downto 0);
        q   : out std_logic_vector(3 downto 0);
        r   : out std_logic_vector(3 downto 0));
end entity;

architecture rtl of div_repro is
  signal q11 : natural range 0 to 11 := 0;
  signal q15 : natural range 0 to 15 := 0;
  signal r4  : natural range 0 to 4 := 0;
  signal r15 : natural range 0 to 15 := 0;
  type tab_t is array (0 to 63) of natural range 0 to 11;
  function mk return tab_t is
    variable t : tab_t;
  begin
    for c in 0 to 63 loop if c/5 <= 11 then t(c) := c/5; else t(c) := 11; end if; end loop;
    return t;
  end function;
  constant tab_c : tab_t := mk;
  constant DIVC  : integer := 5;
begin
  process (clk) begin
    if rising_edge(clk) then
      case VARIANT is
        when 0      => q11 <= conv_integer(a)/5;
        when 1      => q15 <= conv_integer(a)/5;
        when 2      => q11 <= to_integer(unsigned(a))/5;
        when 3      => q11 <= tab_c(conv_integer(a));
        when 4      => r4 <= conv_integer(a) mod 5;   q11 <= conv_integer(a)/5;
        when 5      => r4 <= conv_integer(a) mod DIV; q11 <= conv_integer(a)/DIV;
        when 6      => r15 <= conv_integer(a) mod 5;  q11 <= conv_integer(a)/5;
        when 7      => q11 <= conv_integer(a)/DIV;
        when 9      => q15 <= conv_integer(a)/DIV;
        when 10     => q11 <= to_integer(unsigned(a))/DIV;
        when 11     => q11 <= conv_integer(a)/DIVC;
        when others => q11 <= conv_integer(a)/5;
      end case;
    end if;
  end process;
  process (clk) begin
    if rising_edge(clk) then
      if VARIANT = 8 then r4 <= conv_integer(a) mod 5; end if;
    end if;
  end process;
  q <= std_logic_vector(to_unsigned(q15, 4)) when VARIANT = 1 or VARIANT = 9 else std_logic_vector(to_unsigned(q11, 4));
  r <= std_logic_vector(to_unsigned(r15, 4)) when VARIANT = 6 else std_logic_vector(to_unsigned(r4, 4));
end architecture;
