---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = calc_mem_read_arbiter.vhd
-- 
-- Purpose      = Calculated Memory Arbiter for the read path
-- 
-- Library      = work
-- 
-- Dependencies = None
-- 
-- Author       = V. Vlagkoulis
--
-- Copyright    = University of Piraeus 2020
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use work.log2_pkg.all;

entity calc_mem_read_arbiter is
   generic
     (
     words_per_frame         : integer := 101;
     bits_per_word           : integer := 32;
     subgroups_per_group     : integer := 2
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     -- Calculated Parity Memory
     calc_word_read          : out std_logic;
     calc_word_rd_addr       : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     calc_subgroup_rd_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     calc_word_rd_data       : in  std_logic_vector(bits_per_word - 1 downto 0);
     -- Algorithm ICAP Interface
     icap_calc_word_read     : in  std_logic;
     icap_calc_word_rd_addr  : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     icap_calc_subg_rd_addr  : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     icap_calc_word_rd_data  : out std_logic_vector(bits_per_word - 1 downto 0);
     icap_calc_read_request  : in  std_logic;
     icap_calc_read_grant    : out std_logic;
     -- Algorithm State Machine
     sm_calc_word_read       : in  std_logic;
     sm_calc_word_rd_addr    : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     sm_calc_subg_rd_addr    : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     sm_calc_word_rd_data    : out std_logic_vector(bits_per_word - 1 downto 0);
     sm_calc_read_request    : in  std_logic;
     sm_calc_read_grant      : out std_logic
     );
end calc_mem_read_arbiter;

architecture rtl of calc_mem_read_arbiter is

type state_t                           is (IDLE_S, TRANSFER_S);
signal current_state                   : state_t;
signal toggle_grant                    : std_logic := '0';



begin

-------------------------------------------------------------------------------
-- Signal Assignments
-------------------------------------------------------------------------------
icap_calc_word_rd_data                 <= calc_word_rd_data;
sm_calc_word_rd_data                   <= calc_word_rd_data;
calc_word_read                         <= sm_calc_word_read when (toggle_grant = '1') else icap_calc_word_read;
calc_word_rd_addr                      <= sm_calc_word_rd_addr when (toggle_grant = '1') else icap_calc_word_rd_addr;
calc_subgroup_rd_addr                  <= sm_calc_subg_rd_addr when (toggle_grant = '1') else icap_calc_subg_rd_addr;
            


-------------------------------------------------------------------------------
-- Control Logic
-------------------------------------------------------------------------------
control_logic_p:
  process(clk)
    begin
      if clk'event and clk = '1' then

        if reset = '1' then
          current_state                <= IDLE_S;
          toggle_grant                 <= '0';
          icap_calc_read_grant         <= '0';
          sm_calc_read_grant           <= '0';
        else


          case current_state is

            when IDLE_S =>
              icap_calc_read_grant     <= '0';
              sm_calc_read_grant       <= '0';

              if icap_calc_read_request = '1' or sm_calc_read_request = '1' then
                current_state          <= TRANSFER_S;
              end if;

              if icap_calc_read_request = '0' and sm_calc_read_request = '1' then
                toggle_grant           <= '1';
              else
                toggle_grant           <= '0';
              end if;



            when TRANSFER_S =>

              if toggle_grant = '0' and icap_calc_read_request = '1' then
                icap_calc_read_grant   <= '1';
              else
                icap_calc_read_grant   <= '0';
              end if;

              if toggle_grant = '1' and sm_calc_read_request = '1' then
                sm_calc_read_grant     <= '1';
              else
                sm_calc_read_grant     <= '0';
              end if;

              if (toggle_grant = '0' and icap_calc_read_request = '0') or
                 (toggle_grant = '1' and sm_calc_read_request = '0') then
                current_state          <= IDLE_S;
              end if;


            end case;

        end if;
      end if;
    end process control_logic_p;



end rtl;
