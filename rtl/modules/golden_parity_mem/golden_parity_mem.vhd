---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = golden_parity_mem.vhd
-- 
-- Purpose      = Golden Parity Memory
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
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use work.log2_pkg.all;

entity golden_parity_mem is
   generic
     (
     parity_check_en : boolean := true;  -- 2026-09-03 hardness A/B
     bits_per_word           : integer := 32;
     words_per_frame         : integer := 101;
     frame_addr_width        : integer := 26;
     cols_per_row            : integer := 56; --74;
     top_rows                : integer := 1;
     bot_rows                : integer := 1; --2;
     cols_per_group          : integer := 1;
     subgroups_per_group     : integer := 2;
     frames_per_mem          : integer := 5
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     word_write              : in  std_logic;
     new_frame_write         : in  std_logic;
     group_wr_addr           : in  std_logic_vector(frame_addr_width-1 downto 0);
     subgroup_wr_addr        : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     word_wr_data            : in  std_logic_vector(bits_per_word - 1 downto 0);
     word_read               : in  std_logic;
     new_frame_read          : in  std_logic;
     group_rd_addr           : in  std_logic_vector(frame_addr_width-1 downto 0);
     subgroup_rd_addr        : in  std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     word_rd_valid           : out std_logic := '0';
     word_rd_data            : out std_logic_vector(bits_per_word - 1 downto 0) := (others => '0');
     -- 2026 hardening: per-byte parity error of the word presented on
     -- word_rd_data (same alignment/validity as word_rd_valid).
     word_rd_perr            : out std_logic := '0';
     -- simulation-only fault hook, broadcast to every bank (defaults inert)
     sim_corrupt_pulse       : in std_logic := '0';
     sim_corrupt_addr        : in integer   := 0;
     sim_corrupt_mask        : in std_logic_vector(bits_per_word+bits_per_word/8-1 downto 0) := (others => '0')
     );
end golden_parity_mem;

architecture rtl of golden_parity_mem is


constant col_addr_lsb_c      : integer := 7;
constant row_addr_lsb_c      : integer := 17;
constant top_bot_bit_c       : integer := 22;
constant groups_per_row      : integer := cols_per_row/cols_per_group;

constant mem_addr_width_c    : integer := log2(words_per_frame*frames_per_mem);
signal mem_wr_addr           : std_logic_vector(mem_addr_width_c-1 downto 0) := (others => '0');
signal mem_rd_addr           : std_logic_vector(mem_addr_width_c-1 downto 0) := (others => '0');
signal mem_wr_data           : std_logic_vector(bits_per_word-1 downto 0) := (others => '0');
-- 2026 hardening: element widened by 1 - bit(bits_per_word) carries the
-- pchk_dualportmem parity-error flag alongside the data through the read pipe.
type mem_rd_data_t           is array ((groups_per_row-1)/frames_per_mem downto 0) of std_logic_vector(bits_per_word downto 0);
signal mem_rd_data           : mem_rd_data_t;
type top_mem_rd_data_t       is array (top_rows-1 downto 0) of mem_rd_data_t;
type bot_mem_rd_data_t       is array (bot_rows-1 downto 0) of mem_rd_data_t;
type sub_top_mem_rd_data_t   is array (subgroups_per_group-1 downto 0) of top_mem_rd_data_t;
type sub_bot_mem_rd_data_t   is array (subgroups_per_group-1 downto 0) of bot_mem_rd_data_t;
signal sub_top_mem_rd_data   : sub_top_mem_rd_data_t;
signal sub_bot_mem_rd_data   : sub_bot_mem_rd_data_t;
type top_mem_write_t         is array (top_rows-1 downto 0) of std_logic_vector((groups_per_row-1)/frames_per_mem downto 0);
type bot_mem_write_t         is array (bot_rows-1 downto 0) of std_logic_vector((groups_per_row-1)/frames_per_mem downto 0);
type sub_top_mem_write_t     is array (subgroups_per_group-1 downto 0) of top_mem_write_t;
type sub_bot_mem_write_t     is array (subgroups_per_group-1 downto 0) of bot_mem_write_t;
signal sub_top_mem_write     : sub_top_mem_write_t;
signal sub_bot_mem_write     : sub_bot_mem_write_t;

signal word_wr_data_d        : std_logic_vector(bits_per_word-1 downto 0) := (others => '0');
signal word_rd_data_d        : std_logic_vector(bits_per_word-1 downto 0) := (others => '0');
signal word_write_d          : std_logic;
signal word_read_d           : std_logic_vector(3 downto 0);
signal new_frame_write_d     : std_logic;
signal new_frame_read_d      : std_logic;

signal col_wr_addr           : std_logic_vector(log2(cols_per_row)-1 downto log2(cols_per_group));
signal col_rd_addr           : std_logic_vector(log2(cols_per_row)-1 downto log2(cols_per_group));
signal col_wr_addr_offset    : natural range 0 to frames_per_mem-1 := 0;
signal col_rd_addr_offset    : natural range 0 to frames_per_mem-1 := 0;
signal col_mem_wr_sel        : natural range 0 to (groups_per_row-1)/frames_per_mem := 0;
type col_mem_rd_sel_t        is array (3 downto 0) of natural range 0 to (groups_per_row-1)/frames_per_mem;
signal col_mem_rd_sel        : col_mem_rd_sel_t;

signal top_row_wr_addr       : std_logic_vector(log2(top_rows)-1 downto 0);
signal top_row_rd_addr       : std_logic_vector(log2(top_rows)-1 downto 0);
signal bot_row_wr_addr       : std_logic_vector(log2(bot_rows)-1 downto 0);
signal bot_row_rd_addr       : std_logic_vector(log2(bot_rows)-1 downto 0);
signal top_mem_wr_sel        : natural range 0 to top_rows-1;
type top_mem_rd_sel_t        is array (2 downto 0) of natural range 0 to top_rows-1;
signal top_mem_rd_sel        : top_mem_rd_sel_t;
signal bot_mem_wr_sel        : natural range 0 to bot_rows-1;
type bot_mem_rd_sel_t        is array (2 downto 0) of natural range 0 to bot_rows-1;
signal bot_mem_rd_sel        : bot_mem_rd_sel_t;
signal bot_wr_sel            : std_logic;
signal bot_rd_sel            : std_logic_vector(2 downto 0);

signal sub_wr_sel            : natural range 0 to subgroups_per_group-1 := 0;
type sub_rd_sel_t            is array (2 downto 0) of natural range 0 to subgroups_per_group-1;
signal sub_rd_sel            : sub_rd_sel_t;



begin

-------------------------------------------------------------------------------
-- Internal Signal Assignments
-------------------------------------------------------------------------------
col_wr_addr        <= group_wr_addr(col_addr_lsb_c+log2(cols_per_row)-1 downto col_addr_lsb_c+log2(cols_per_group));
col_rd_addr        <= group_rd_addr(col_addr_lsb_c+log2(cols_per_row)-1 downto col_addr_lsb_c+log2(cols_per_group));
top_row_wr_addr    <= group_wr_addr(row_addr_lsb_c+log2(top_rows)-1 downto row_addr_lsb_c);
top_row_rd_addr    <= group_rd_addr(row_addr_lsb_c+log2(top_rows)-1 downto row_addr_lsb_c);
bot_row_wr_addr    <= group_wr_addr(row_addr_lsb_c+log2(bot_rows)-1 downto row_addr_lsb_c);
bot_row_rd_addr    <= group_rd_addr(row_addr_lsb_c+log2(bot_rows)-1 downto row_addr_lsb_c);


-------------------------------------------------------------------------------
-- Control Logic
-------------------------------------------------------------------------------
control_write_p:
  process(clk)
    begin
      if clk'event and clk = '1' then
        -----------------------------------------------------------------------
        -- 3 pipeline stages are inserted in order to increase perforrmance.
        -- At the 1st pipeline stage, the address of each memory are resolved.
        -- At the 2nd pipeline stage, the memory selection are resolved.
        -- At the 3rd pipeline stage, the data have been already written to the memory cell.
        -----------------------------------------------------------------------

        if reset = '1' then
          word_wr_data_d       <= (others => '0');
          word_write_d         <= '0';
          new_frame_write_d    <= '0';
          col_wr_addr_offset   <= 0;
          col_mem_wr_sel       <= 0;
          top_mem_wr_sel       <= 0;
          bot_mem_wr_sel       <= 0;
          sub_wr_sel           <= 0;
          mem_wr_data          <= (others => '0');
          mem_wr_addr          <= (others => '0');
          sub_top_mem_write    <= (others => (others => (others => '0')));
          sub_bot_mem_write    <= (others => (others => (others => '0')));
        else

          ---------------------------------------------------------------------
          -- 1st pipeline stage
          ---------------------------------------------------------------------
          word_wr_data_d       <= word_wr_data;
          word_write_d         <= word_write;
          new_frame_write_d    <= new_frame_write;
          -- The col_wr_addr_offset is the frame pointer into each memory according to the column address
          -- given that each memory includes "frames_per_mem" frames.
          col_wr_addr_offset   <= conv_integer(col_wr_addr) mod frames_per_mem;
          -- The col_mem_wr_sel indicates the memory selection according to the rest column address 
          col_mem_wr_sel       <= conv_integer(col_wr_addr) / frames_per_mem;
          -- The top_mem_wr_sel indicates the memory selection according to the top row address 
          top_mem_wr_sel       <= conv_integer(top_row_wr_addr);
          -- The bot_mem_wr_sel indicates the memory selection according to the bot row address 
          bot_mem_wr_sel       <= conv_integer(bot_row_wr_addr);
          -- The bot_wr_sel indicates the memory selection according to the bottom address 
          bot_wr_sel           <= group_wr_addr(top_bot_bit_c);
          -- The sub_wr_sel indicates the memory selection according to the subgroup address 
          sub_wr_sel           <= conv_integer(subgroup_wr_addr);


          ---------------------------------------------------------------------
          -- 2nd pipeline stage
          ---------------------------------------------------------------------
          mem_wr_data          <= word_wr_data_d;
          -- The mem_wr_addr is the address of each memory. It is initialized
          -- according to the col_wr_addr_offset at the first cycle of the transfer 
          -- and it is incremented by 1 during the rest cycles of the transfer 
          -- until the entire frame has been completed.
          if new_frame_write_d = '1' then
            case col_wr_addr_offset is
              when 0 =>
                mem_wr_addr    <= conv_std_logic_vector(0*words_per_frame, mem_addr_width_c);
              when 1 =>
                mem_wr_addr    <= conv_std_logic_vector(1*words_per_frame, mem_addr_width_c);
              when 2 =>
                mem_wr_addr    <= conv_std_logic_vector(2*words_per_frame, mem_addr_width_c);
              when 3 =>
                mem_wr_addr    <= conv_std_logic_vector(3*words_per_frame, mem_addr_width_c);
              when 4 =>
                mem_wr_addr    <= conv_std_logic_vector(4*words_per_frame, mem_addr_width_c);
              when others =>
                mem_wr_addr    <= conv_std_logic_vector(0*words_per_frame, mem_addr_width_c);
            end case;
          elsif word_write_d = '1' then
            mem_wr_addr        <= mem_wr_addr + 1;
          end if;

          -- From the following signal arrays, one write selection signal corresponds to each memory.
          -- It is asserted one signal only during a frame write.
          sub_top_mem_write    <= (others => (others => (others => '0')));
          sub_bot_mem_write    <= (others => (others => (others => '0')));

          for j in 0 to (groups_per_row-1)/frames_per_mem loop
            for s in 0 to subgroups_per_group-1 loop
              if s = sub_wr_sel and j = col_mem_wr_sel then

                for i in 0 to top_rows-1 loop
                  if i = top_mem_wr_sel then
                    sub_top_mem_write(s)(i)(j)  <= word_write_d and (not bot_wr_sel);
                  end if;
                end loop;

                for i in 0 to bot_rows-1 loop
                  if i = bot_mem_wr_sel then
                    sub_bot_mem_write(s)(i)(j)  <= word_write_d and bot_wr_sel;
                  end if;
                end loop;

              end if;
            end loop;
          end loop;

        end if;
      end if;
    end process control_write_p;



control_read_p:
  process(clk)
    begin
      if clk'event and clk = '1' then
        -----------------------------------------------------------------------
        -- 5 pipeline stages are inserted in order to increase perforrmance.
        -- At the 1st pipeline stage, the address of each memory are resolved.
        -- At the 2nd pipeline stage, the memory selection are resolved.
        -- At the 3rd pipeline stage, the data have been already written to the memory cell.
        -----------------------------------------------------------------------

        if reset = '1' then
          word_read_d          <= (others => '0');
          new_frame_read_d     <= '0';
          col_rd_addr_offset   <= 0;
          col_mem_rd_sel       <= (others => 0);
          top_mem_rd_sel       <= (others => 0);
          bot_mem_rd_sel       <= (others => 0);
          sub_rd_sel           <= (others => 0);
          bot_rd_sel           <= (others => '0');
          mem_rd_addr          <= (others => '0');
          mem_rd_data          <= (others => (others => '0'));
          word_rd_valid        <= '0';
          word_rd_data         <= (others => '0');
        else

          -------------------------------------------------------------------
          -- 1st pipeline stage
          -------------------------------------------------------------------      
          word_read_d(0)       <= word_read;
          new_frame_read_d     <= new_frame_read;
          -- The col_rd_addr_offset is the frame pointer into each memory according to the column address
          -- given that each memory includes "frames_per_mem" frames.
          col_rd_addr_offset   <= conv_integer(col_rd_addr) mod frames_per_mem;
          -- The col_mem_rd_sel indicates the memory selection according to the rest column address 
          col_mem_rd_sel(0)    <= conv_integer(col_rd_addr) / frames_per_mem;
          -- The top_mem_rd_sel indicates the memory selection according to the top row address 
          top_mem_rd_sel(0)    <= conv_integer(top_row_rd_addr);
          -- The bot_mem_rd_sel indicates the memory selection according to the bot row address 
          bot_mem_rd_sel(0)    <= conv_integer(bot_row_rd_addr);
          -- The bot_rd_sel indicates the memory selection according to the bottom address 
          bot_rd_sel(0)        <= group_rd_addr(top_bot_bit_c);
          -- The sub_rd_sel indicates the memory selection according to the subgroup address 
          sub_rd_sel(0)        <= conv_integer(subgroup_rd_addr);


          ---------------------------------------------------------------------
          -- 2nd pipeline stage
          -------------------------------------------------------------------
          word_read_d(1)       <= word_read_d(0);
          col_mem_rd_sel(1)    <= col_mem_rd_sel(0);
          top_mem_rd_sel(1)    <= top_mem_rd_sel(0);
          bot_mem_rd_sel(1)    <= bot_mem_rd_sel(0);
          bot_rd_sel(1)        <= bot_rd_sel(0);
          sub_rd_sel(1)        <= sub_rd_sel(0);
          -- The mem_rd_addr is the address of each memory. It is initialized
          -- according to the col_rd_addr_offset at the first cycle of the transfer 
          -- and it is incremented by 1 during the rest cycles of the transfer 
          -- until the entire frame has been completed.
          if new_frame_read_d = '1' then
            case col_rd_addr_offset is
              when 0 =>
                mem_rd_addr    <= conv_std_logic_vector(0*words_per_frame, mem_addr_width_c);
              when 1 =>
                mem_rd_addr    <= conv_std_logic_vector(1*words_per_frame, mem_addr_width_c);
              when 2 =>
                mem_rd_addr    <= conv_std_logic_vector(2*words_per_frame, mem_addr_width_c);
              when 3 =>
                mem_rd_addr    <= conv_std_logic_vector(3*words_per_frame, mem_addr_width_c);
              when 4 =>
                mem_rd_addr    <= conv_std_logic_vector(4*words_per_frame, mem_addr_width_c);
              when others =>
                mem_rd_addr    <= conv_std_logic_vector(0*words_per_frame, mem_addr_width_c);
            end case;
          elsif word_read_d(0) = '1' then
            mem_rd_addr        <= mem_rd_addr + 1;
          end if;


          -------------------------------------------------------------------
          -- 3rd pipeline stage
          -------------------------------------------------------------------
          -- The latency inserted by each memory to output the data.
          word_read_d(2)       <= word_read_d(1);
          col_mem_rd_sel(2)    <= col_mem_rd_sel(1);
          top_mem_rd_sel(2)    <= top_mem_rd_sel(1);
          bot_mem_rd_sel(2)    <= bot_mem_rd_sel(1);
          bot_rd_sel(2)        <= bot_rd_sel(1);
          sub_rd_sel(2)        <= sub_rd_sel(1);


          -------------------------------------------------------------------
          -- 4th pipeline stage
          -------------------------------------------------------------------
          word_read_d(3)       <= word_read_d(2);
          col_mem_rd_sel(3)    <= col_mem_rd_sel(2);
          -- The mem_rd_data retains an intermediate stage of the memories output, 
          -- one data for each column, by multiplexing the memories output.
          if bot_rd_sel(2) = '1' then
            mem_rd_data        <= sub_bot_mem_rd_data(sub_rd_sel(2))(bot_mem_rd_sel(2));
          else
            mem_rd_data        <= sub_top_mem_rd_data(sub_rd_sel(2))(top_mem_rd_sel(2));
          end if;


          -------------------------------------------------------------------
          -- 5th pipeline stage
          -------------------------------------------------------------------
          -- This is the last pipeline stage which outputs data. 
          word_rd_data         <= mem_rd_data(col_mem_rd_sel(3))(bits_per_word-1 downto 0);
          word_rd_perr         <= mem_rd_data(col_mem_rd_sel(3))(bits_per_word) and word_read_d(3);
          -- An output signal is also asserted to indicate that the output data is valid.
          word_rd_valid        <= word_read_d(3);

        end if;
      end if;
    end process control_read_p;


-------------------------------------------------------------------------------
-- Memory Instantiation
-------------------------------------------------------------------------------
-- It is organized in a number of dual port memories according to the following rules:
-- a) Each memory retains up to "frames_per_mem" group frames.
-- b) The number of memories per row are equal to the number of groups per row.
-- c) The number of memories for top/bot are equal to the number of rows per top/bot.
-- d) The number of memories per subgroup are equal to the number of subgroups per group.

subgroup_mems_g: for s in 0 to subgroups_per_group-1 generate
  top_mems_g: for i in 0 to top_rows-1 generate
    row_mems_g: for j in 0 to (groups_per_row-1)/frames_per_mem generate
      col_mems : entity work.pchk_dualportmem  -- 2026 hardening: byte-parity protected
         generic map
           (
           check_en    => parity_check_en,
           addr_width  => mem_addr_width_c,
           data_width  => bits_per_word
           )
         port map
           (
           clk         => clk,
           wr_en       => sub_top_mem_write(s)(i)(j),
           wr_addr     => mem_wr_addr,
           data_in     => mem_wr_data,
           rd_en       => '1',
           rd_addr     => mem_rd_addr,
           data_out    => sub_top_mem_rd_data(s)(i)(j)(bits_per_word-1 downto 0),
           perr        => sub_top_mem_rd_data(s)(i)(j)(bits_per_word),
           sim_corrupt_pulse => sim_corrupt_pulse,
           sim_corrupt_addr  => sim_corrupt_addr,
           sim_corrupt_mask  => sim_corrupt_mask
           );
    end generate row_mems_g;
  end generate top_mems_g;


  bot_mems_g: for i in 0 to bot_rows-1 generate
    row_mems_g: for j in 0 to (groups_per_row-1)/frames_per_mem generate
      col_mems : entity work.pchk_dualportmem  -- 2026 hardening: byte-parity protected
         generic map
           (
           check_en    => parity_check_en,
           addr_width  => mem_addr_width_c,
           data_width  => bits_per_word
           )
         port map
           (
           clk         => clk,
           wr_en       => sub_bot_mem_write(s)(i)(j),
           wr_addr     => mem_wr_addr,
           data_in     => mem_wr_data,
           rd_en       => '1',
           rd_addr     => mem_rd_addr,
           data_out    => sub_bot_mem_rd_data(s)(i)(j)(bits_per_word-1 downto 0),
           perr        => sub_bot_mem_rd_data(s)(i)(j)(bits_per_word),
           sim_corrupt_pulse => sim_corrupt_pulse,
           sim_corrupt_addr  => sim_corrupt_addr,
           sim_corrupt_mask  => sim_corrupt_mask
           );
    end generate row_mems_g;
  end generate bot_mems_g;
end generate subgroup_mems_g;

  
end rtl;
