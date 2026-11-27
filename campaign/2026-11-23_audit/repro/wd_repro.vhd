-- wd_repro: the progress watchdog of rtl/v1.8/scrubber_ip.vhd in isolation.
-- Declarations (lines 239-242) and the process body (watchdog_p, lines
-- 1085-1136) are copied verbatim; the hold-off inputs are tied to "scrubber
-- hung, nothing holding the watchdog off".
--   default generics : the build as it is (wd_timeout_cycles = 268435456)
--   -gHW_WRAP=true   : counter wraps at 2**24 as the synthesised 24-bit
--                      register does (simulation stops on the range error
--                      otherwise)
--   -gwd_timeout_cycles=8388608 : the pre-2026-09-01 value (control)
library ieee;
use ieee.std_logic_1164.all;

entity wd_repro is
  generic (wd_timeout_cycles : integer := 268435456;
           HW_WRAP           : boolean := false;
           NCYC              : integer := 300000000);
end wd_repro;

architecture tb of wd_repro is
  signal clk : std_logic := '0';
  signal reset : std_logic := '0';
  signal enable : std_logic := '1';
  signal parity_calc_done, sh_busy, inj_req, inj_grant, alg_req, alg_grant, alg_busy : std_logic := '0';
  -- verbatim declarations
  signal wd_rst                     : std_logic := '0';
  signal wd_cnt                     : integer range 0 to 16777215 := 0;
  signal wd_hold                    : integer range 0 to 31 := 0;
  signal wd_fires                   : integer range 0 to 255 := 0;
begin
  watchdog_p: process(clk)
  begin
    if rising_edge(clk) then
      if reset = '1' or wd_timeout_cycles = 0 then
        wd_cnt  <= 0;
        wd_rst  <= '0';
        wd_hold <= 0;
      elsif wd_hold /= 0 then
        wd_rst  <= '1';
        wd_cnt  <= 0;
        wd_hold <= wd_hold - 1;
        if wd_hold = 1 then
          wd_rst <= '0';
        end if;
      elsif enable = '0' or parity_calc_done = '1'
            or inj_req = '1' or inj_grant = '1'
            or (alg_req = '1' and alg_busy = '1')
            or (alg_grant = '1' and alg_busy = '1')
            or sh_busy = '1' then
        wd_cnt <= 0;
      elsif wd_cnt = wd_timeout_cycles then
        wd_hold  <= 16;
        wd_fires <= wd_fires + 1;
        report "WATCHDOG fired at " & time'image(now);
      else
        if HW_WRAP then
          wd_cnt <= (wd_cnt + 1) mod 16777216;   -- what a 24-bit register does
        else
          wd_cnt <= wd_cnt + 1;                  -- verbatim
        end if;
      end if;
    end if;
  end process;

  process
  begin
    for i in 1 to NCYC loop
      clk <= '1'; wait for 5 ns; clk <= '0'; wait for 5 ns;
    end loop;
    report "WD RESULT timeout=" & integer'image(wd_timeout_cycles) & " hw_wrap=" & boolean'image(HW_WRAP)
         & " after " & time'image(now) & " of a hung scrubber: wd_fires=" & integer'image(wd_fires);
    wait;
  end process;
end tb;
