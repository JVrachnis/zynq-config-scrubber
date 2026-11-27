----------------------------------------------------------------------------------
-- Company:
-- Engineer: J. Vrachnis
--
-- Create Date: 09/14/2020 02:37:28 PM
-- Design Name:
-- Module Name: parity_calculator - rtl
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
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use work.log2_pkg.all;

entity parity_calculator is
  generic(
  total_frames: integer:=5153;
  words_per_frame: integer:=101;
  bits_per_word: integer:=32;
  max_frames_per_group: integer:=64;
  subgroups_per_group: integer:=2;
  frame_addr_width: integer:=26
  );
  Port (
  ----Control Interface----
  clk: in std_logic;
  reset: in std_logic;
  start_frame_addr:in std_logic_vector(frame_addr_width-1 downto 0);
  end_frame_addr:in std_logic_vector(frame_addr_width-1 downto 0);
  ----FRAME ECC primitive Interface----
  fecc_far: in std_logic_vector(frame_addr_width-1 downto 0);
  ----Syndromes Handler Interface----
  group_frame_addr: in std_logic_vector(frame_addr_width-1 downto 0);
  start_parity_calc: in std_logic;
  parity_calc_done: out std_logic;
  
  ----Golden Parity Memory Interface----
  pmem_word_write: out std_logic;
  pmem_new_frame_write: out std_logic;
  pmem_group_wr_addr: out std_logic_vector(frame_addr_width-1 downto 0);
  pmem_subgroup_wr_addr: out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
  pmem_word_wr_data: out std_logic_vector(bits_per_word-1 downto 0);
  pmem_word_read: out std_logic;
  pmem_new_frame_read: out std_logic;
  pmem_group_rd_addr: out std_logic_vector(frame_addr_width-1 downto 0);
  pmem_subgroup_rd_addr: out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
  pmem_word_rd_valid: in std_logic;
  pmem_word_rd_data: in std_logic_vector(bits_per_word-1 downto 0);

  ----Calculated Parity Memory Interface----
  calc_word_read : out std_logic;
  calc_word_rd_addr:out std_logic_vector(log2(words_per_frame)-1 downto 0);
  calc_subgroup_rd_addr:out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
  calc_word_rd_data :in std_logic_vector(bits_per_word-1 downto 0);
  calc_word_write : out std_logic;
  calc_word_wr_addr: out std_logic_vector(log2(words_per_frame)-1 downto 0);
  calc_subgroup_wr_addr: out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
  calc_word_wr_data : out std_logic_vector(bits_per_word-1 downto 0);

  ----ICAP Arbiter Interface----
  icap_request        : out std_logic;
  icap_grant          : in std_logic;
  icap_start          : out std_logic;
  icap_stop           : out std_logic;
  icap_write_command  : out std_logic;
  icap_register_access: out std_logic;
  icap_desync         : out std_logic;
  icap_busy           : in std_logic;
  icap_synced         : in std_logic;
  icap_data_in_fetch  : in std_logic;
  icap_data_out_valid : in std_logic;
  icap_frame_addr: out std_logic_vector(frame_addr_width-1 downto 0);
  icap_num_of_frames: out std_logic_vector(log2(total_frames)-1 downto 0);
  icap_current_frame_index: in std_logic_vector(log2(max_frames_per_group)-1 downto 0);
  icap_current_word_index: in std_logic_vector(log2(words_per_frame)-1 downto 0);
  icap_word_in: out std_logic_vector(bits_per_word-1 downto 0);
  icap_word_out: in std_logic_vector(bits_per_word-1 downto 0)

  );
end parity_calculator;

architecture rtl of parity_calculator is

 -- types --
 TYPE parity_calculation_state_type IS (idle, read_mem ,parity_calc, stop_read_mem);

 ---- group change detection ----
 -- the group is determent by the msb of fecc_far
 signal next_far_group,current_far_group:std_logic_vector(frame_addr_width-log2(max_frames_per_group)-1 downto 0);
 signal next_far_group_change: std_logic;
 ---- frame change detection ----

 signal next_far,current_far:std_logic_vector(frame_addr_width-1 downto 0);
 signal far_changed: std_logic;-- on for one cycle

 ---- state machine ----
 signal parity_calculation_state,next_parity_calculation_state: parity_calculation_state_type:=idle;
 ---- status ----
 signal initialized_first_frame,initialized:std_logic:='0';

 signal next_subgroup,current_subgroup,next_word_subgroup:std_logic_vector(log2(subgroups_per_group)-1 downto 0);

 signal next_word_index: std_logic_vector(log2(words_per_frame)-1 downto 0);
 
 signal pmem_group_wr_addr_l: std_logic_vector(frame_addr_width-1 downto 0);
 signal pmem_subgroup_wr_addr_l: std_logic_vector(log2(subgroups_per_group)-1 downto 0);
 signal pmem_group_rd_addr_l: std_logic_vector(frame_addr_width-1 downto 0);
 signal pmem_subgroup_rd_addr_l: std_logic_vector(log2(subgroups_per_group)-1 downto 0);
 signal calc_word_wr_addr_l: std_logic_vector(log2(words_per_frame)-1 downto 0);
 signal calc_subgroup_wr_addr_l: std_logic_vector(log2(subgroups_per_group)-1 downto 0);
begin
  -------------------------------------------------------------------------------
  -- Internal Signal Assignments
  -------------------------------------------------------------------------------
 next_far_group<=fecc_far(frame_addr_width-1 downto log2(max_frames_per_group));
---- next subgroup calculation ----
 next_subgroup<=conv_std_logic_vector(conv_integer(fecc_far) mod subgroups_per_group,next_subgroup'length);
 calc_word_wr_addr <= calc_word_wr_addr_l;
 calc_subgroup_wr_addr <= calc_subgroup_wr_addr_l;

 calc_word_read<='1';
 calc_word_rd_addr <= next_word_index;
 calc_subgroup_rd_addr <= next_word_subgroup;

 pmem_group_wr_addr <=  pmem_group_wr_addr_l;
 pmem_subgroup_wr_addr <=  pmem_subgroup_wr_addr_l;

 pmem_group_rd_addr <=pmem_group_rd_addr_l;
 pmem_subgroup_rd_addr <=pmem_subgroup_rd_addr_l;




 icap_write_command  <='0';
 icap_register_access<='0';
 icap_word_in        <=(others =>'0');



 state_transition:process(clk)
 begin
  if rising_edge(clk) then
   if reset='1' then
    parity_calculation_state<=idle;
   else
    parity_calculation_state<=next_parity_calculation_state;
   end if;
  end if;
 end process;
  state_machine:process(parity_calculation_state,initialized,start_parity_calc,icap_current_word_index,icap_busy,next_far_group_change,next_far_group,icap_synced)
  begin
    next_parity_calculation_state<=parity_calculation_state;
    case parity_calculation_state is
      when idle =>
        if initialized = '0' or start_parity_calc ='1' then
          next_parity_calculation_state <=read_mem;
        end if;
      when read_mem =>
        if conv_integer(icap_current_word_index)=100 and icap_busy='1' then
          next_parity_calculation_state<=parity_calc;
        end if;
      when parity_calc =>
      if initialized = '1' and conv_integer(icap_current_word_index)=100 and next_far_group_change='1' then
          next_parity_calculation_state <=stop_read_mem;
      elsif conv_integer(icap_current_word_index)=100 and fecc_far=end_frame_addr then
          next_parity_calculation_state <= stop_read_mem;
      end if;
      when stop_read_mem =>
        if icap_synced='0' then
          next_parity_calculation_state <= idle;
        end if;
    end case;
  end process;
 main:process(clk)
 begin
  if rising_edge(clk) then
   if reset='1' then
    initialized_first_frame<='0';
   else
     

    ---- group change detection ----
    next_far_group_change<='0';
    if current_far_group /= next_far_group then
     next_far_group_change<='1';
    end if;
    
    
    if conv_integer(icap_current_word_index)=100 then
        next_word_index<=(others=>'0');
    else  
      next_word_index<=conv_std_logic_vector(conv_integer(icap_current_word_index)+1,next_word_index'length);
    end if;
    if conv_integer(icap_current_word_index)=99 then
      next_word_subgroup<=next_subgroup;
    end if;
    
    if conv_integer(icap_current_word_index)=100 and icap_data_out_valid='1' then
      current_far<=fecc_far;
      current_far_group<=next_far_group;
      current_subgroup<=next_subgroup;
    end if;
    if conv_integer(icap_current_word_index)=100 then
      pmem_new_frame_write<='1';
    end if;
    ---- parity calculation ----
    icap_request        <='1';
    icap_start          <='0';
    icap_desync         <='0';
    icap_stop           <='0';
    
    parity_calc_done<='0';
    pmem_word_read<='0';
    pmem_new_frame_write<='0';
    pmem_new_frame_read<='0';
    pmem_word_write<='0';
    calc_word_write <='0';
    calc_word_wr_data <=(others =>'0');
    pmem_word_wr_data <=(others =>'0');

    if initialized = '0' then
     icap_frame_addr   <= start_frame_addr;
     icap_num_of_frames<= conv_std_logic_vector(total_frames,icap_num_of_frames'length);
    else
     icap_frame_addr   <= group_frame_addr;
     icap_num_of_frames<= conv_std_logic_vector(max_frames_per_group,icap_num_of_frames'length);
    end if;

    case parity_calculation_state is
      when idle =>
      icap_request        <='0';
      when read_mem =>
        icap_start  <='1';
        if initialized = '0' then
         current_far_group <= start_frame_addr(frame_addr_width-1 downto log2(max_frames_per_group));
         current_subgroup  <= conv_std_logic_vector(conv_integer(start_frame_addr) mod subgroups_per_group,current_subgroup'length);
        else
         current_far_group <= group_frame_addr(frame_addr_width-1 downto log2(max_frames_per_group));
         current_subgroup  <= conv_std_logic_vector(conv_integer(group_frame_addr) mod subgroups_per_group,current_subgroup'length);
        end if;



        if conv_integer(icap_current_word_index)=95 and icap_busy='1' and icap_data_out_valid='0' then
          pmem_word_read<= '1';
          pmem_new_frame_read<='1';

          pmem_group_rd_addr_l <= next_far_group & (log2(max_frames_per_group)-1 downto 0 => '0');
          pmem_subgroup_rd_addr_l <= next_subgroup;
        elsif conv_integer(icap_current_word_index)>95 and icap_busy='1' and icap_data_out_valid='0' then
          pmem_word_read<= '1';
        end if;
        
      when parity_calc =>
        
        
        calc_word_wr_addr_l<=icap_current_word_index;
        calc_subgroup_wr_addr_l<=current_subgroup;
        pmem_group_wr_addr_l    <= current_far_group & (log2(max_frames_per_group)-1 downto 0 => '0');
        pmem_subgroup_wr_addr_l <=  current_subgroup;
        if conv_integer(icap_current_word_index)=100 then
          initialized_first_frame<='1';
        end if;
        if initialized = '0' then
            
            pmem_word_write<='1';
          else
            calc_word_write <='1';
         end if;
        if  conv_integer(current_far(log2(max_frames_per_group)-1 downto 0)) <2 then
          
          
          if initialized = '0' then
            
            pmem_word_wr_data<=icap_word_out;
          else
            calc_word_wr_data <= icap_word_out xor pmem_word_rd_data;
         end if;
        else
          
          if initialized = '0' then
            pmem_word_wr_data<=icap_word_out xor pmem_word_rd_data;
          else
            calc_word_wr_data <= icap_word_out xor calc_word_rd_data;
         end if;
        end if;
        
        pmem_word_read<= '1';
        pmem_new_frame_read<='0';

        if icap_current_word_index=95 then
          pmem_new_frame_read<='1';
          pmem_group_rd_addr_l <= next_far_group & (log2(max_frames_per_group)-1 downto 0 => '0');
          pmem_subgroup_rd_addr_l <= next_subgroup;
        end if;

      when stop_read_mem =>
        if icap_synced = '0' then
          if initialized = '1' then
            parity_calc_done<='0';
          else
            initialized<='1';
          end if;
        end if;

        icap_desync<='1';
        icap_stop<='1';
      when others=> null;
    end case;
   end if;
  end if;
 end process;
end rtl;
