---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = calc_parity_mem.vhd
-- 
-- Purpose      = Calculated Parity Memory
-- 
-- Library      = work
-- 
-- Dependencies = log2_pkg
-- 
-- Author       = V. Vlagkoulis
--
-- Copyright    = University of Piraeus 2020
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use work.log2_pkg.all;

entity calc_parity_mem is
   generic
     (
     bits_per_word           : integer := 32;
     words_per_frame         : integer := 101;
     subgroups_per_group     : integer := 2
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     -- Parity Calculator Interface
     calc_word_write         : in  std_logic;
     calc_word_wr_addr       : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     calc_subgroup_wr_addr   : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     calc_word_wr_data       : in  std_logic_vector(bits_per_word - 1 downto 0);
     calc_word_read          : in  std_logic;
     calc_word_rd_addr       : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     calc_subgroup_rd_addr   : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     calc_word_rd_data       : out std_logic_vector(bits_per_word - 1 downto 0);
     -- Algorithm Calculator Interface
     alg_word_write          : in  std_logic;
     alg_word_wr_addr        : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     alg_subgroup_wr_addr    : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     alg_word_wr_data        : in  std_logic_vector(bits_per_word - 1 downto 0);
     alg_word_read           : in  std_logic;
     alg_word_rd_addr        : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     alg_subgroup_rd_addr    : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     alg_word_rd_data        : out std_logic_vector(bits_per_word - 1 downto 0)
     );
end calc_parity_mem;

architecture rtl of calc_parity_mem is


constant mem_addr_width_c    : integer := log2(words_per_frame*subgroups_per_group);
signal mem_rd_addr           : std_logic_vector(mem_addr_width_c-1 downto 0) := (others => '0');
signal mem_wr_addr           : std_logic_vector(mem_addr_width_c-1 downto 0) := (others => '0');
signal mem_wr_data           : std_logic_vector(bits_per_word-1 downto 0) := (others => '0');
signal mem_rd_data           : std_logic_vector(bits_per_word-1 downto 0) := (others => '0');
signal mem_write             : std_logic := '0';



begin

-------------------------------------------------------------------------------
-- Signal Assignments
-------------------------------------------------------------------------------
mem_rd_addr                  <= calc_subgroup_rd_addr & calc_word_rd_addr when (calc_word_read = '1') 
                                else alg_subgroup_rd_addr & alg_word_rd_addr;
calc_word_rd_data            <= mem_rd_data;
alg_word_rd_data             <= mem_rd_data;


-------------------------------------------------------------------------------
-- Control Logic
-------------------------------------------------------------------------------
control_logic_p:
  process(clk)
    begin
      if clk'event and clk = '1' then

        if reset = '1' then
          mem_write          <= '0';
          mem_wr_data        <= (others => '0');
        else

          mem_write          <= calc_word_write or alg_word_write;

          if calc_word_write = '1' then
            mem_wr_data      <= calc_word_wr_data;
            mem_wr_addr      <= calc_subgroup_wr_addr & calc_word_wr_addr;
          else
            mem_wr_data      <= alg_word_wr_data;
            mem_wr_addr      <= alg_subgroup_wr_addr & alg_word_wr_addr;
          end if;


        end if;
      end if;
    end process control_logic_p;



-------------------------------------------------------------------------------
-- Memory Instantiation
-------------------------------------------------------------------------------
mem_module : entity work.dualportmem
  generic map
    (
    addr_width     => mem_addr_width_c,
    data_width     => bits_per_word
    )
  port map
    (
    clk            => clk,
    wr_en          => mem_write,
    wr_addr        => mem_wr_addr,
    data_in        => mem_wr_data,
    rd_en          => '1',
    rd_addr        => mem_rd_addr,
    data_out       => mem_rd_data
    );

  
end rtl;
