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
  syndromes_mem_offset:in std_logic_vector(log2(max_frames_per_group)-1 downto 0);
  err_frame_address:out std_logic_vector(log2(max_frames_per_group)-1 downto 0);
  err_frame_synword:out std_logic_vector(6 downto 0);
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
  type   state_t             is (idle, store_error ,parity_calc, error_correction);

  --fwft_fifo
  signal fifo_write_mem          :  std_logic:='0';
  signal fifo_read_mem           :  std_logic:='0';
  signal fifo_data_in            :  std_logic_vector(bits_per_word - 1 downto 0):= (others => '0');
  signal fifo_data_out           :  std_logic_vector(bits_per_word - 1 downto 0):= (others => '0');
  signal fifo_data_count         :  std_logic_vector(6 downto 0):= (others => '0');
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
  -- state ,machine signals
  signal current_state,next_state: state_t:=idle;
  Signal error_timeout_counter: std_logic_vector(log2(scanned_groups_without_error)-1 downto 0):=(others=>'0');
  Signal error_timeout: std_logic:='0';
  signal end_of_group:std_logic:='0';
  signal synword_unprossesed :integer:=0;
  -- group data
  signal no_space_for_new_group           : std_logic:='0';
  signal syndrome_mem_last_entry_index    : std_logic_vector(log2(syndromes_mem_entries)-1 downto 0) := (others => '0');
  signal syndrome_group_first_entry_index : std_logic_vector(log2(syndromes_mem_entries)-1 downto 0) := (others => '0');
  signal syndromes_in_group               : std_logic_vector(log2(max_frames_per_group)-1 downto 0) := (others => '0');
  signal error_in_group: std_logic:='0';
  signal single_frame_subgroup_flag:std_logic_vector(subgroups_per_group-1 downto 0):=(others=>'0');
  signal multiple_frame_subgroup_flag:std_logic_vector(subgroups_per_group-1 downto 0):=(others=>'0');
  signal subgroup:integer:=0;
  -- fecc --
  signal fecc_syndromevalid_d: std_logic;
  signal delayed_far: std_logic_vector(frame_addr_width-1 downto 0):=(others=>'0');
begin
  -- getting the subgroup from the frame
  subgroup              <= conv_integer(delayed_far(log2(max_frames_per_group)-1 downto 0)) mod subgroups_per_group;
  -- getting the word possision from the syndrome
  err_frame_synword     <= mem_rd_data(11 downto 5) - 25 when  mem_rd_data(11 downto 5) <  32
                      else mem_rd_data(11 downto 5) - 26 when  mem_rd_data(11 downto 5) <  64
                      else mem_rd_data(11 downto 5) - 27 when  mem_rd_data(11 downto 5) <= 127
                      else conv_std_logic_vector(102,err_frame_synword'length);
  -- spliting the group data from the fifo
  err_group_address(frame_addr_width-1 downto log2(max_frames_per_group))
                        <= fifo_data_out(frame_addr_width-1 downto log2(max_frames_per_group));

  err_frame_count       <= fifo_data_out(log2(max_frames_per_group)-1 downto 0);
  single_frame_in_subgr <= fifo_data_out(bits_per_word-1 downto bits_per_word - subgroups_per_group);
  group_frame_address   <= fifo_data_out(frame_addr_width-1 downto log2(max_frames_per_group))&"000000";
  -- spliting the frame data from the memory
  err_frame_address     <= mem_rd_data(bits_per_word -1 downto bits_per_word-log2(max_frames_per_group));
  synword_unprossesed   <= conv_integer(mem_rd_data(11 downto 5));
  err_frame_synbit      <= mem_rd_data(4 downto 0);
  odd_errors_in_frame   <= mem_wr_data(12) when conv_integer(mem_wr_data(11 downto 0))/= 0 else '0';
  mem_read              <= read_syndromes_mem;
  mem_rd_addr           <= syndromes_mem_offset+syndrome_group_first_entry_index;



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

  state_machine:process(current_state,fecc_syndromevalid,fecc_eccerror,fecc_far,end_frame_addr,error_timeout_counter,syndrome_mem_last_entry_index,fifo_empty,fifo_progempty,parity_calc_done,error_correction_done)
  begin
    next_state <= current_state;
    case current_state is
      when idle=>
        -- idling until erroniues syndrome is detected
        if fecc_syndromevalid = '1' and fecc_eccerror = '1' then
          next_state<=store_error;
        end if;
      when store_error=>
        -- storing the error and waiting for others untile timeout is reached or
        -- the end of device is reached or not enouph space left in memory or fifo
        if fecc_syndromevalid = '0' and fecc_syndromevalid_d='1'
           and
           ( fecc_far = end_frame_addr or error_timeout_counter = 1
              or
           ( syndrome_mem_last_entry_index > (syndromes_mem_entries-max_frames_per_group)
           and conv_integer(fecc_far(log2(max_frames_per_group)-1 downto 0)) = 0 ))
        then
          next_state <= parity_calc;
        end if;
      when parity_calc=>
        -- request from the parity calculator to calculate the parity of the first
        -- group and wait intile ready
        if parity_calc_done='1' then
          next_state <= error_correction;
        end if;
      when error_correction=>
        -- initiate error correction, when error correction is done, if the fifo
        -- is empty it will go idle and wait for erroniues syndrome otherwise
        -- it will move to the parity calculation to calculate the next group
        if error_correction_done='1' then
          if fifo_progempty='1' then
            next_state <= idle;
          else
            next_state <= parity_calc;
          end if;
        end if;
      when others =>
        next_state <= idle;
    end case;
  end process;
  main:process(clk)
  begin
    if rising_edge(clk) then
      if reset='1' then
        start_parity_calc                <= '0';
        error_in_group                   <= '0';
        error_timeout_counter            <= (others=>'0');
        delayed_far                      <= (others=>'0');
        -- den eimai sigouros an xriazonte edo giati ginonte reset kai otan to
        -- currnet state einai idle
        syndrome_group_first_entry_index <= (others =>'0');
        syndrome_mem_last_entry_index    <= (others =>'0');
        single_frame_subgroup_flag       <= (others =>'0');
        multiple_frame_subgroup_flag     <= (others =>'0');
        fecc_syndromevalid_d             <= '0';
      else
        start_parity_calc                <= '0';
        fifo_write_mem         <='0';
        fifo_read_mem          <='0';
        mem_write              <='0';
        start_error_correction <='0';
        -- fecc_far shows the next far, delaying it so we can have the address of
        -- the current frame
        if fecc_syndromevalid='1' then
          delayed_far <= fecc_far;
        end if;
          fecc_syndromevalid_d<=fecc_syndromevalid;


        case current_state is
          when idle=>
            syndrome_group_first_entry_index <= (others =>'0');
            syndrome_mem_last_entry_index    <= (others =>'0');
            single_frame_subgroup_flag       <= (others =>'0');
            multiple_frame_subgroup_flag     <= (others =>'0');
            error_timeout_counter            <= conv_std_logic_vector(scanned_groups_without_error, error_timeout_counter'length);
            -- save the first syndrome and ititialize the error storing
            if fecc_syndromevalid = '1' and fecc_eccerror = '1' then
              syndromes_in_group <=  (0=>'1',others =>'0');
              -- this means that the subgroup has only one error so far
              single_frame_subgroup_flag(conv_integer(delayed_far(log2(max_frames_per_group)-1 downto 0)) mod subgroups_per_group)
                                 <= '1';
              mem_write          <= '1';
            end if;
          when store_error=>
            -- handling the timeout timer
            -- checking if the group has an error otherwise it will count down
            -- at 0 the storing error will stop
            -- it resets every time there is an erroniues group
            -- so the device doesnt wait a long time before starting to correct

            if conv_integer(delayed_far(log2(max_frames_per_group)-1 downto 0)) = 0
               and fecc_syndromevalid = '1'
            then
              error_in_group <= fecc_eccerror;
              if
                ( error_in_group = '1' or fecc_eccerror = '1' or syndromes_in_group > 0)
              then
                error_timeout_counter <= conv_std_logic_vector(scanned_groups_without_error, error_timeout_counter'length);
              else
                error_timeout_counter <= error_timeout_counter-1;
              end if;
            elsif fecc_syndromevalid = '1' then
              error_in_group <= error_in_group or fecc_eccerror;
            end if;

            -- storing the previus processed group data to the fifo when
            -- the group changes or memory full or the next frame is the end of the device
            if (fecc_far = end_frame_addr
                or syndrome_mem_last_entry_index = (syndromes_mem_entries-1)
                or conv_integer(fecc_far(log2(max_frames_per_group) -1 downto 0)) = 0)
               and fecc_syndromevalid = '0' and fecc_syndromevalid_d='1'
               and  syndromes_in_group > 0
            then
                fifo_write_mem <= '1';
                fifo_data_in(bits_per_word-1 downto bits_per_word - subgroups_per_group)
                               <= single_frame_subgroup_flag;
                fifo_data_in(log2(max_frames_per_group)-1 downto 0)
                               <= syndromes_in_group;
                fifo_data_in(frame_addr_width-1 downto log2(max_frames_per_group))
                               <= delayed_far(frame_addr_width-1 downto log2(max_frames_per_group));
            -- initializing the data group data
            elsif conv_integer(delayed_far(log2(max_frames_per_group) -1 downto 0)) = 0-- this is so it doesnt get trigerd at the 00000000 frame address
                and fecc_syndromevalid = '1' and fecc_eccerror='1'
            then
              -- initializing the group data for erroniues group
              error_timeout_counter        <= conv_std_logic_vector(scanned_groups_without_error, error_timeout_counter'length);
              syndromes_in_group           <=  (0=>'1',others =>'0');
              single_frame_subgroup_flag(subgroup)
                                             <= '1';
              multiple_frame_subgroup_flag <= (others =>'0');
            elsif conv_integer(delayed_far(log2(max_frames_per_group) -1 downto 0)) = 0-- this is so it doesnt get trigerd at the 00000000 frame address
                and fecc_syndromevalid = '1' and fecc_eccerror='0'
            then
              -- initializing the group data for "non erroniues" group
              error_timeout_counter        <= error_timeout_counter-1;
              syndromes_in_group           <= (others =>'0');
              single_frame_subgroup_flag   <= (others =>'0');
              multiple_frame_subgroup_flag <= (others =>'0');

            elsif fecc_syndromevalid = '1'
               and fecc_eccerror = '1'
               and syndrome_mem_last_entry_index < (syndromes_mem_entries-1)
            then
              --reset the timeout counter
              error_timeout_counter         <= conv_std_logic_vector(scanned_groups_without_error, error_timeout_counter'length);
              -- writing to the memory the erroniues syndrome data
              mem_write   <= '1';
              -- compining the frame data to be writen to the memory
              mem_wr_data(bits_per_word -1 downto bits_per_word -log2(max_frames_per_group))
                                    <= delayed_far(log2(max_frames_per_group)-1 downto 0);

              mem_wr_data(log2(words_per_frame)+log2(bits_per_word) downto 0)
                                    <= fecc_syndrome;

              mem_wr_addr           <= syndrome_mem_last_entry_index;
              -- calculating the indexing
              syndrome_mem_last_entry_index <= syndrome_mem_last_entry_index + 1;
              syndromes_in_group            <= syndromes_in_group +1;

              -- calculating if there is a single frame erroniues group or not
              if single_frame_subgroup_flag(subgroup) = '0'
                 and multiple_frame_subgroup_flag(subgroup) = '0'
              then
                single_frame_subgroup_flag(subgroup)   <= '1';
              elsif single_frame_subgroup_flag(subgroup) = '1'
                    and multiple_frame_subgroup_flag(subgroup) = '0'
              then
                single_frame_subgroup_flag(subgroup)   <= '0';
                multiple_frame_subgroup_flag(subgroup) <= '1';
              end if;
            end if;


          when parity_calc=>
          -- starting the parity calculations
            if parity_calc_done = '0' and fifo_empty = '0' then
              start_parity_calc <= '1';
            end if;
          when error_correction=>
            -- starting the error correction, when done.. it reads the next group
            -- data from the fifo to prepare it for calculation
            if error_correction_done = '1' then
              syndrome_group_first_entry_index <= syndrome_group_first_entry_index
                  +conv_integer(fifo_data_out(log2(max_frames_per_group)-1 downto 0));

              fifo_read_mem                    <= '1';
            else
              start_error_correction           <= '1';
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
    progempty_threshold=> 2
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
    data_count         =>fifo_data_count,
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
