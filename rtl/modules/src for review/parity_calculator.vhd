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
  words_per_frame: integer:=101;
  bits_per_word: integer:=32;
  max_frames_per_group: integer:=64;
  subgroups_per_group: integer:=2;
  frame_addr_width: integer:=26;
  pre_initialized : std_logic:='0'
  );
  Port (
  ----Control Interface----
  clk                   : in std_logic;
  reset                 : in std_logic;
  start_frame_addr      : in std_logic_vector(frame_addr_width-1 downto 0);
  end_frame_addr        : in std_logic_vector(frame_addr_width-1 downto 0);
  ----FRAME ECC primitive Interface----
  fecc_far              : in std_logic_vector(frame_addr_width-1 downto 0);
  ----Syndromes Handler Interface----
  group_frame_addr      : in std_logic_vector(frame_addr_width-1 downto 0);
  start_parity_calc     : in std_logic;
  parity_calc_done      : out std_logic;

  ----Golden Parity Memory Interface----
  pmem_word_write         : out std_logic;
  pmem_new_frame_write    : out std_logic;
  pmem_group_wr_addr      : out std_logic_vector(frame_addr_width-1 downto 0);
  pmem_subgroup_wr_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
  pmem_word_wr_data       : out std_logic_vector(bits_per_word-1 downto 0);
  pmem_word_read          : out std_logic;
  pmem_new_frame_read     : out std_logic;
  pmem_group_rd_addr      : out std_logic_vector(frame_addr_width-1 downto 0);
  pmem_subgroup_rd_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
  pmem_word_rd_valid      : in std_logic;
  pmem_word_rd_data       : in std_logic_vector(bits_per_word-1 downto 0);

  ----Calculated Parity Memory Interface----
  calc_word_read          : out std_logic;
  calc_word_rd_addr       : out std_logic_vector(log2(words_per_frame)-1 downto 0);
  calc_subgroup_rd_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
  calc_word_rd_data       : in std_logic_vector(bits_per_word-1 downto 0);
  calc_word_write         : out std_logic;
  calc_word_wr_addr       : out std_logic_vector(log2(words_per_frame)-1 downto 0);
  calc_subgroup_wr_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
  calc_word_wr_data       : out std_logic_vector(bits_per_word-1 downto 0);

  ----ICAP Arbiter Interface----
  icap_request             : out std_logic;
  icap_grant               : in std_logic;
  icap_start               : out std_logic;
  icap_stop                : out std_logic;
  icap_write_command       : out std_logic;
  icap_register_access     : out std_logic;
  icap_desync              : out std_logic;
  icap_busy                : in std_logic;
  icap_synced              : in std_logic;
  icap_data_in_fetch       : in std_logic;
  icap_data_out_valid      : in std_logic;
  icap_frame_addr          : out std_logic_vector(frame_addr_width-1 downto 0);
  icap_num_of_frames       : out std_logic_vector(19 downto 0); --change(1)
  icap_current_frame_index : in std_logic_vector(19 downto 0); --change(1)
  icap_current_word_index  : in std_logic_vector(log2(words_per_frame)-1 downto 0);
  icap_data_in             : out std_logic_vector(bits_per_word-1 downto 0);
  icap_data_out            : in std_logic_vector(bits_per_word-1 downto 0)

  );
end parity_calculator;

architecture rtl of parity_calculator is

 -- types --
 type   state_t is (idle, read_mem ,parity_calc, stop_read_mem);

 ---- group change detection ----
 -- the group is determent by the msb of fecc_far
 signal next_far_group             : std_logic_vector(frame_addr_width-log2(max_frames_per_group)-1 downto 0);
 signal current_far_group          : std_logic_vector(frame_addr_width-log2(max_frames_per_group)-1 downto 0);
 signal next_far_group_change      : std_logic;
 ---- frame change detection ----

 signal current_far                : std_logic_vector(frame_addr_width-1 downto 0);

 ---- state machine ----
 signal current_state               : state_t := idle;
 signal next_state                  : state_t := idle;
 ---- status ----
 signal initialized                 : std_logic := pre_initialized;

 signal next_subgroup               : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
 signal current_subgroup            : std_logic_vector(log2(subgroups_per_group)-1 downto 0);

 --change(7)
 --signal next_word_subgroup          : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
 --signal next_word_index             : std_logic_vector(log2(words_per_frame)-1 downto 0);
 --signal pmem_group_wr_addr_l        : std_logic_vector(frame_addr_width-1 downto 0);
 --signal pmem_subgroup_wr_addr_l     : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
 --signal pmem_group_rd_addr_l        : std_logic_vector(frame_addr_width-1 downto 0);
 --signal pmem_subgroup_rd_addr_l     : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
 --signal calc_word_wr_addr_l         : std_logic_vector(log2(words_per_frame)-1 downto 0);
 --signal calc_subgroup_wr_addr_l     : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
begin
  -------------------------------------------------------------------------------
  -- Internal Signal Assignments
  -------------------------------------------------------------------------------
 next_far_group        <= fecc_far(frame_addr_width-1 downto log2(max_frames_per_group));
 ---- next subgroup calculation ----
 next_subgroup         <= conv_std_logic_vector(conv_integer(fecc_far) mod subgroups_per_group,next_subgroup'length);
 calc_word_read        <= '1';
 icap_num_of_frames <= (others => '1');
 icap_write_command    <= '0';
 icap_register_access  <= '0';
 icap_data_in          <= (others =>'0');

 -- removed the local signals and outputing directy to the interface signals change(7)
 --calc_word_wr_addr     <= calc_word_wr_addr_l;
 --calc_subgroup_wr_addr <= calc_subgroup_wr_addr_l;

 --calc_word_rd_addr     <= next_word_index;
 --calc_subgroup_rd_addr <= next_word_subgroup;

 --pmem_group_wr_addr    <= pmem_group_wr_addr_l;
 --pmem_subgroup_wr_addr <= pmem_subgroup_wr_addr_l;
 --pmem_group_rd_addr    <= pmem_group_rd_addr_l;
 --pmem_subgroup_rd_addr <= pmem_subgroup_rd_addr_l;



 state_transition:process(clk)
 begin
  if rising_edge(clk) then
   if reset='1' then
    current_state <= idle;
   else
    current_state <= next_state;
   end if;
  end if;
 end process;
  state_machine:process(current_state,initialized,start_parity_calc,icap_current_word_index,icap_busy,icap_grant,fecc_far,end_frame_addr,next_far_group_change,icap_synced)
  begin
    next_state <= current_state;
    case current_state is
      when idle =>
        -- automaticaly start golden parity calculation if the memory hasnt been initialized
        -- or wait for external signal to start_parity_calc to calculate the temp
        -- parity frame for the given group
        if initialized = '0' or start_parity_calc ='1' then
          next_state <= read_mem;
        end if;
      when read_mem =>
        -- wait for the icape to finish reading the dummy frame then move to parity
        -- calculation some memory preparetion/ syncronization is been done
        -- at this state because the memory has a 5 cycle delay to give the first
        -- requested entry
        if icap_current_word_index = words_per_frame-1
           and icap_busy  = '1'
           and icap_grant = '1' then
          next_state <= parity_calc;
        end if;
      when parity_calc =>
        -- calculating the parity frame(s) depeding if the memory was
        -- been initialized or not it will initialze here
        -- or it will calculate the temp parity frame for the given group
        if initialized = '1'
           and icap_current_word_index = words_per_frame-1
           and next_far_group_change = '1' then
            next_state <= stop_read_mem;
        elsif icap_current_word_index=words_per_frame-1
              and fecc_far = end_frame_addr then
            next_state <= stop_read_mem;
        end if;
      when stop_read_mem =>
        -- its waiting for the icape to be desyncronised safely
        if icap_synced='0' then
          next_state <= idle;
        end if;
    end case;
  end process;
 main:process(clk)
 begin
  if rising_edge(clk) then
   if reset = '1' then
    initialized          <= pre_initialized;
    next_far_group_change<= '0';
   else
    -- default values --
    icap_request         <= '1';
    icap_start           <= '0';
    icap_desync          <= '0';
    icap_stop            <= '0';
    parity_calc_done     <= '0';
    pmem_word_read       <= '0';
    pmem_new_frame_write <= '0';
    pmem_new_frame_read  <= '0';
    pmem_word_write      <= '0';
    calc_word_write      <= '0';
    calc_word_wr_data    <= (others =>'0');
    pmem_word_wr_data    <= (others =>'0');
    current_far_group    <= (others =>'0');
    current_far          <= (others =>'0');
    current_subgroup     <= (others =>'0');
    calc_subgroup_rd_addr<= (others =>'0');
    calc_word_rd_addr    <= (others =>'0');
    pmem_group_wr_addr   <= (others =>'0');
    pmem_subgroup_wr_addr<= (others =>'0');
    pmem_group_rd_addr   <= (others =>'0');
    pmem_subgroup_rd_addr<= (others =>'0');
    calc_word_wr_addr    <= (others =>'0');
    calc_subgroup_wr_addr<= (others =>'0');
    ---- group change detection ----
    -- detecting the group change is important to bring the next group frame
    -- from the memory --allowd the change(1) to happen easier
    next_far_group_change<= '0';
    if current_far_group /= next_far_group then
     next_far_group_change <= '1';
    end if;
    -- calculating the next word index so it can be pre-loaded from the memory
    if icap_current_word_index = words_per_frame-1 then
      calc_word_rd_addr    <= (others=>'0');
    else
      calc_word_rd_addr    <= icap_current_word_index+1;
    end if;
    -- calculating the next subgroup so it can be pre-loaded from the memory
    if icap_current_word_index = words_per_frame-2 then
      calc_subgroup_rd_addr <= next_subgroup;
    end if;
    if icap_current_word_index = words_per_frame-1 then
      pmem_new_frame_write  <= '1';
    end if;

    -- requesting from the icape the whole device if the memory hasnt been initialized
    -- or a group given externaly by the syndrome handler
    if initialized = '0' then
     icap_frame_addr    <= start_frame_addr;

    else
     icap_frame_addr    <= group_frame_addr;
     --icap_num_of_frames <= conv_std_logic_vector(max_frames_per_group,icap_num_of_frames'length);-- change(1)
    end if;
    case current_state is
      when idle =>
        icap_request  <= '0';
      when read_mem =>
        icap_start    <= '1';
        -- for pipeline reasons initialiing the current_far_group and the current_subgroup
        if initialized = '0' then
         current_far_group <= start_frame_addr(frame_addr_width-1 downto log2(max_frames_per_group));
         current_subgroup  <= conv_std_logic_vector(conv_integer(start_frame_addr)
                              mod subgroups_per_group,current_subgroup'length);
        else
         current_far_group <= group_frame_addr(frame_addr_width-1 downto log2(max_frames_per_group));
         current_subgroup  <= conv_std_logic_vector(conv_integer(group_frame_addr)
                              mod subgroups_per_group,current_subgroup'length);
        end if;
        -- for pipeline reasons start reading from the memory before the icap
        -- needs the data. the Golden Parity Memory takes 5 cycles to output valid data
        -- after it recived the pmem_word_read command 
        if icap_current_word_index = words_per_frame-6
           and icap_busy = '1'
           and icap_data_out_valid = '0' then
          pmem_word_read          <= '1';
          pmem_new_frame_read     <= '1';
          pmem_group_rd_addr      <= next_far_group & (log2(max_frames_per_group)-1 downto 0 => '0');
          pmem_subgroup_rd_addr   <= next_subgroup;
        elsif icap_current_word_index > words_per_frame-6
              and icap_busy='1'
              and icap_data_out_valid='0' then
          pmem_word_read <= '1';
        end if;
      when parity_calc =>
        -- fecc_far shows the next far, delaying it so we can have the address of
        -- the current frame
        if icap_current_word_index = words_per_frame-1 and icap_data_out_valid='1' then
          current_far           <= fecc_far;
          current_far_group     <= next_far_group;
          current_subgroup      <= next_subgroup;
        end if;
        -- handling memory addresses
        calc_word_wr_addr     <= icap_current_word_index;
        calc_subgroup_wr_addr <= current_subgroup;
        pmem_group_wr_addr    <= current_far_group & (log2(max_frames_per_group)-1 downto 0 => '0');
        pmem_subgroup_wr_addr <= current_subgroup;
        -- enebling the correct memory for the data to be read from and write to
        -- if unitialized then the Golden Parity Memory will be initialized
        -- otherwise the Calculated Parity Memory will be calculated
        if initialized = '0' then
          pmem_word_write <= '1';
        else
          calc_word_write <= '1';
        end if;
        -- doing the parity calculation to calculate the golden parity memory
        if  current_far(log2(max_frames_per_group)-1 downto 0) <2 then
          if initialized = '0' then
            pmem_word_wr_data <= icap_data_out;
          else
            calc_word_wr_data <= icap_data_out xor pmem_word_rd_data;
         end if;
        else
          -- doing the parity calculation to calculate the temp parity group frame
          if initialized = '0' then
            pmem_word_wr_data <= icap_data_out xor pmem_word_rd_data;
          else
            calc_word_wr_data <= icap_data_out xor calc_word_rd_data;
         end if;
        end if;
        -- for pipeline reasons starting to read the next frame from the
        -- Golden Parity Memory to have it ready for the icap at the correct time
        pmem_word_read      <= '1';
        pmem_new_frame_read <= '0';
        if icap_current_word_index = words_per_frame-6 then
          pmem_new_frame_read   <= '1';
          pmem_group_rd_addr    <= next_far_group & (log2(max_frames_per_group)-1 downto 0 => '0');
          pmem_subgroup_rd_addr <= next_subgroup;
        end if;
        -- finishing the calculation when the last word of the group is reached
        -- if calculating one group or when the last word of the end frame
        -- if calculating the memory -- this allows for the change(1) to work
        if initialized = '1'
           and icap_current_word_index = words_per_frame-1
           and next_far_group_change = '1' then
          parity_calc_done        <= '1';
        elsif icap_current_word_index = words_per_frame-1
              and fecc_far = end_frame_addr then
          parity_calc_done        <= '1';
        end if;
      when stop_read_mem =>
        --safely desyncronising the icape and then freeing the Arbiter
        icap_desync  <= '1';
        icap_stop    <= '1';
        if icap_synced = '0' then
          if initialized = '1' then
            parity_calc_done <= '1';
          else
            initialized      <= '1';
          end if;
        end if;
      when others=> null;
    end case;
   end if;
  end if;
 end process;
end rtl;
