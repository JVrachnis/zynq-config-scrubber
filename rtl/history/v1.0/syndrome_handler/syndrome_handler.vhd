----------------------------------------------------------------------------------
-- Company:
-- Engineer: J. Vrachnis
--
-- Create Date: 09/20/2020 05:40:52 PM
-- Design Name:
-- Module Name: syndrome_handler - Behavioral
-- Project Name:
-- Target Devices:
-- Tool Versions:
-- Description:
--
-- Dependencies:
--
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--
----------------------------------------------------------------------------------


library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use work.log2_pkg.all;

entity syndrome_handler is
  Generic (
  scanned_groups_without_error: integer:=	128;
  syndromes_mem_entries:	integer:=	128;
  words_per_frame:	integer:=	101;
  bits_per_word:	integer:=	32;
  max_frames_per_group:	integer:=	64;
  subgroups_per_group:	integer:=	2;
  frame_addr_width:	integer:=	26
  );
  Port (
  --Control Interface
  clk:in std_logic;
  reset:in std_logic;
  start_frame_addr:in std_logic_vector(frame_addr_width-1 downto 0);
  end_frame_addr:in std_logic_vector(frame_addr_width-1 downto 0);
  crc_only:out std_logic;
  --FRAME ECC primitive Interface
  fecc_syndromevalid:in std_logic;
  fecc_eccerror:in std_logic;
  fecc_syndrome:in std_logic_vector(log2(words_per_frame)+log2(bits_per_word) downto 0);
  fecc_crcerror:in std_logic;
  fecc_far:in std_logic_vector(frame_addr_width-1 downto 0);
  fecc_synword:in std_logic_vector(log2(words_per_frame)-1 downto 0);
  fecc_synbit:in std_logic_vector(log2(bits_per_word)-1 downto 0);
  fecc_eccerrorsingle:in std_logic;
  --Parity Calculator Interface
  group_frame_address:out std_logic_vector(frame_addr_width-1 downto 0);
  start_parity_calc:out std_logic;
  parity_calc_done:in std_logic;
  --2D EDC Algorithm Interface:
  start_error_correction:out std_logic;
  err_group_address:out std_logic_vector(frame_addr_width-1 downto 0);
  err_frame_count:out std_logic_vector(log2(max_frames_per_group)-1 downto 0);
  single_frame_in_subgr:out std_logic_vector(subgroups_per_group-1 downto 0);
  read_syndromes_mem:in std_logic;
  syndromes_mem_offset:in std_logic_vector(log2(syndromes_mem_entries)-1 downto 0);
  err_frame_address:out std_logic_vector(log2(max_frames_per_group)-1 downto 0);
  err_frame_synword:out std_logic_vector(7 downto 0);
  err_frame_synbit:out std_logic_vector(4 downto 0);
  odd_errors_in_frame:out std_logic;
  error_correction_done:in std_logic
  );
end syndrome_handler;

architecture Behavioral of syndrome_handler is
  component fwft_fifo
  generic
    (
    async_reset        : boolean := true;
    sync_reset         : boolean := true;
    width              : integer := 32;
    depth              : integer := 256;
    progfull_threshold : integer := 128;
    progfull_threshold2: integer := 128;
    progempty_threshold: integer := 128
    );
  port
    (
    clk                : in  std_logic;
    areset_n           : in  std_logic;
    sreset             : in  std_logic;
    write_mem          : in  std_logic;
    read_mem           : in  std_logic;
    data_in            : in  std_logic_vector(width - 1 downto 0);
    data_out           : out std_logic_vector(width - 1 downto 0);
    data_count         : out std_logic_vector(log2(depth) downto 0);
    empty              : out std_logic;
    full               : out std_logic;
    progempty          : out std_logic;
    progfull           : out std_logic;
    progfull2          : out std_logic
    );
  end component;
  pure function get_word_pos(syndrome_word : std_logic_vector(7 downto 0))
    return std_logic_vector is
        variable word_pos : std_logic_vector(syndrome_word'range);
    begin
        
        if syndrome_word < X"A0" then
        word_pos:=conv_std_logic_vector( (conv_integer(syndrome_word)- 25),syndrome_word'length);
        elsif syndrome_word < X"C0" then
        word_pos:=conv_std_logic_vector(conv_integer(syndrome_word) - 26,syndrome_word'length);
        elsif syndrome_word <= X"FF" then
        word_pos:=conv_std_logic_vector(conv_integer(syndrome_word) - 27,syndrome_word'length);
        end if;
        return word_pos;
    end get_word_pos;
  TYPE syndrome_handler_state_type IS (idle, store_error ,parity_calc, error_correction);

  --fwft_fifo
  signal fifo_write_mem          :  std_logic:='0';
  signal fifo_read_mem           :  std_logic:='0';
  signal fifo_data_in            :  std_logic_vector(bits_per_word - 1 downto 0):= (others => '0');
  signal fifo_data_out           :  std_logic_vector(bits_per_word - 1 downto 0):= (others => '0');
  signal fifo_data_count         :  std_logic_vector(log2(syndromes_mem_entries-max_frames_per_group)-1 downto 0):= (others => '0');
  signal fifo_empty              :  std_logic:='0';
  signal fifo_full               :  std_logic:='0';
  signal fifo_progempty          :  std_logic:='0';
  signal fifo_progfull           :  std_logic:='0';
  signal fifo_progfull2          :  std_logic:='0';
  -- mem
  signal mem_rd_addr           : std_logic_vector(log2(syndromes_mem_entries)-1 downto 0) := (others => '0');
  signal mem_wr_addr           : std_logic_vector(log2(syndromes_mem_entries)-1 downto 0) := (others => '0');
  signal mem_wr_data           : std_logic_vector(bits_per_word-1 downto 0) := (others => '0');
  signal mem_rd_data           : std_logic_vector(bits_per_word-1 downto 0) := (others => '0');
  signal mem_write             : std_logic := '0';
  signal mem_read              : std_logic := '0';

  signal syndrome_handler_state,next_syndrome_handler_state: syndrome_handler_state_type:=idle;
  signal far_delay: std_logic_vector(frame_addr_width-1 downto 0):=(others=>'0');
  signal current_far: std_logic_vector(frame_addr_width-1 downto 0):=(others=>'0');
  signal last_far: std_logic_vector(frame_addr_width-1 downto 0):=(others=>'0');

  signal no_space_for_new_group: std_logic:='0';
  signal syndrome_mem_last_entry_index:integer:=0;
  signal syndrome_group_first_entry_index:integer:=0;
  signal syndromes_in_group,last_syndromes_in_group:integer:=0;

  Signal error_timeout_counter: integer:=0;
  Signal error_timeout: std_logic:='0';
  signal error_in_group: std_logic:='0';

  signal single_frame_subgroup_flag,last_single_frame_subgroup_flag:std_logic_vector(subgroups_per_group-1 downto 0):=(others=>'0');
  signal multiple_frame_subgroup_flag:std_logic_vector(subgroups_per_group-1 downto 0):=(others=>'0');

  signal subgroup:integer:=0;
  signal end_of_group:std_logic:='0';

begin
  subgroup <= conv_integer(current_far(log2(max_frames_per_group)-1 downto 0)) mod subgroups_per_group;

  err_group_address(frame_addr_width-1 downto log2(max_frames_per_group))<=fifo_data_out(frame_addr_width-1 downto log2(max_frames_per_group));
  err_frame_count<= fifo_data_out(log2(max_frames_per_group)-1 downto 0);
  single_frame_in_subgr<=fifo_data_out(bits_per_word-1 downto bits_per_word - subgroups_per_group);


  err_frame_address<=mem_rd_data(bits_per_word -1 downto bits_per_word-log2(max_frames_per_group));
  err_frame_synword<=get_word_pos(mem_rd_data(12 downto 5));
  err_frame_synbit<=mem_rd_data(4 downto 0);

  odd_errors_in_frame<=mem_wr_data(11) when conv_integer(mem_wr_data(10 downto 0))/= 0 else '0';

  mem_read<=read_syndromes_mem;
  mem_rd_addr <= syndromes_mem_offset+syndrome_group_first_entry_index;
  mem_wr_data(bits_per_word -1 downto bits_per_word -log2(max_frames_per_group)) <= current_far(log2(max_frames_per_group)-1 downto 0);
  mem_wr_data(log2(words_per_frame)+log2(bits_per_word) downto 0) <= fecc_syndrome;
  group_frame_address<=fifo_data_out(frame_addr_width-1 downto log2(max_frames_per_group))&"000000";

  mem_wr_addr<=conv_std_logic_vector(syndrome_mem_last_entry_index,mem_wr_addr'length);
  state_transition:process(clk)
  begin
    if rising_edge(clk) then
      if reset='1' then
       syndrome_handler_state<=idle;
      else
       syndrome_handler_state<=next_syndrome_handler_state;
      end if;
    end if;
  end process;

  state_machine:process(syndrome_handler_state,fecc_syndromevalid,fecc_eccerror,fecc_far,end_frame_addr,error_timeout_counter,syndrome_mem_last_entry_index,parity_calc_done,error_correction_done)
  begin
    next_syndrome_handler_state <= syndrome_handler_state;
    case syndrome_handler_state is
      when idle=>
        if fecc_syndromevalid='1' and fecc_eccerror='1' then
          next_syndrome_handler_state<=store_error;
        end if;
      when store_error=>
        if fecc_syndromevalid='1' and( fecc_far = end_frame_addr or error_timeout_counter=0 or (syndrome_mem_last_entry_index>(syndromes_mem_entries-max_frames_per_group) and conv_integer(current_far(log2(max_frames_per_group)-1 downto 0))=0 )) then
          next_syndrome_handler_state<=parity_calc;
        end if;
      when parity_calc=>
        if parity_calc_done='1' then
          next_syndrome_handler_state<=error_correction;
        end if;
      when error_correction=>
        if error_correction_done='1' then
          if fifo_empty='1' then
            next_syndrome_handler_state<=idle;
          else
            next_syndrome_handler_state<=parity_calc;
          end if;
        end if;
      when others =>
        next_syndrome_handler_state<=idle;
    end case;
  end process;
  main:process(clk)
  begin
    if rising_edge(clk) then
      start_parity_calc<='0';
      if reset='1' then
        error_in_group<='0';
        error_timeout_counter<=scanned_groups_without_error;
        far_delay<=(others=>'0');
        current_far<=(others=>'0');
      else
        
        if fecc_syndromevalid='1' then
          far_delay<=fecc_far;
          current_far<=far_delay;
          last_far<=current_far;
        end if;
        error_in_group<=error_in_group;
        if conv_integer(current_far(log2(max_frames_per_group)-1 downto 0))=0 and fecc_syndromevalid='1' then
          error_in_group<=fecc_eccerror;
        elsif fecc_syndromevalid='1' then
          error_in_group<=error_in_group or fecc_eccerror;
        end if;
        if conv_integer(current_far(log2(max_frames_per_group)-1 downto 0))=0 and fecc_syndromevalid='1' then
          if (error_in_group='1' or fecc_eccerror='1') then
            error_timeout_counter<=scanned_groups_without_error;
          else
            error_timeout_counter<=error_timeout_counter-1;
          end if;
        end if;
        fifo_write_mem<='0';
        fifo_read_mem<='0';
        mem_write<='0';
        case syndrome_handler_state is
          when idle=>
            single_frame_subgroup_flag<=(others =>'0');
            multiple_frame_subgroup_flag<=(others =>'0');

            error_timeout_counter<=scanned_groups_without_error;
            if fecc_syndromevalid='1' and fecc_eccerror='1' then
              syndrome_mem_last_entry_index<=0;
              syndromes_in_group<=1;
              single_frame_subgroup_flag(subgroup)<='1';
              mem_write   <= '1';
            end if;
          when store_error=>
          if syndrome_mem_last_entry_index<(syndromes_mem_entries-1) then
            if (fecc_far = end_frame_addr or error_timeout_counter=0 or syndrome_mem_last_entry_index=(syndromes_mem_entries-1)or (conv_integer(fecc_far(log2(max_frames_per_group) -1 downto 0))=0 and conv_integer(fecc_far(frame_addr_width-1 downto 0))/=0)) and fecc_syndromevalid='1' then
              if syndromes_in_group >0 then
                fifo_write_mem<='1';
                fifo_data_in(bits_per_word-1 downto bits_per_word - subgroups_per_group)<=last_single_frame_subgroup_flag;
                fifo_data_in(log2(max_frames_per_group)-1 downto 0)<= conv_std_logic_vector(last_syndromes_in_group,log2(max_frames_per_group));
                fifo_data_in(frame_addr_width-1 downto log2(max_frames_per_group))<=last_far(frame_addr_width-1 downto log2(max_frames_per_group));
              end if;
              if fecc_eccerror='1' then
                error_timeout_counter<=scanned_groups_without_error;

                syndromes_in_group<=1;
                single_frame_subgroup_flag(subgroup)<='1';
                multiple_frame_subgroup_flag<=(others =>'0');
              else
                error_timeout_counter<=error_timeout_counter-1;
                syndromes_in_group<=0;
                single_frame_subgroup_flag<=(others =>'0');
                multiple_frame_subgroup_flag<=(others =>'0');
              end if;
            elsif (fecc_syndromevalid='1' and fecc_eccerror='1') then
              if single_frame_subgroup_flag(subgroup) ='0' and multiple_frame_subgroup_flag(subgroup) ='0' then
                single_frame_subgroup_flag(subgroup)<='1';
              elsif single_frame_subgroup_flag(subgroup) ='1' and multiple_frame_subgroup_flag(subgroup) ='0' then
                single_frame_subgroup_flag(subgroup)<='0';
                multiple_frame_subgroup_flag(subgroup)<='1';
              end if;
              last_single_frame_subgroup_flag<=single_frame_subgroup_flag;
              syndrome_mem_last_entry_index<=syndrome_mem_last_entry_index + 1;
              last_syndromes_in_group<=syndromes_in_group;
              syndromes_in_group<=syndromes_in_group +1;
            end if;
            if (fecc_syndromevalid='1' and fecc_eccerror='1' and syndrome_mem_last_entry_index<(syndromes_mem_entries-1)) then
              mem_write   <= '1';
              
            end if;
            end if;
          when parity_calc=>
            if parity_calc_done='0' and fifo_empty='0' then
              start_parity_calc<='1';
            end if;
          when error_correction=>
          start_error_correction<='1';
          if error_correction_done='1' then
            syndrome_group_first_entry_index<=syndrome_group_first_entry_index+conv_integer(fifo_data_out(log2(max_frames_per_group)-1 downto 0));
            fifo_read_mem<='1';
          end if;

          when others =>
          null;
        end case;
      end if;
    end if;
  end process;
  fifo:fwft_fifo
  generic
  map
    (
    async_reset        => false,
    sync_reset         => true,
    width              => 32,
    depth              => syndromes_mem_entries-max_frames_per_group,
    progfull_threshold => 128,
    progfull_threshold2=> 128,
    progempty_threshold=> 128
    )
  port
    map
    (
    areset_n           =>'0',
    clk                =>clk,
    sreset             =>reset,
    write_mem          =>fifo_write_mem,
    read_mem           =>fifo_read_mem,
    data_in            =>fifo_data_in,
    data_out           =>fifo_data_out,
    data_count         =>open,
    empty              =>fifo_empty,
    full               =>fifo_full,
    progempty          =>fifo_progempty,
    progfull           =>fifo_progfull,
    progfull2          =>fifo_progfull2
    );
    mem_module : entity work.dualportmem
      generic map
        (
        addr_width     => log2(syndromes_mem_entries),
        data_width     => bits_per_word
        )
      port map
        (
        clk            => clk,
        wr_en          => mem_write,
        wr_addr        => mem_wr_addr,
        data_in        => mem_wr_data,
        rd_en          => mem_read,
        rd_addr        => mem_rd_addr,
        data_out       => mem_rd_data
        );
end Behavioral;
