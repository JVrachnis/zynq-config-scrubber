---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
--
-- File         = icap_controller.vhd
--
-- Purpose      = ICAP Controller
--
-- Library      = work
--
-- Dependencies = None
--
-- Author       = J. Vrachnis
--
-- Copyright    = University of Piraeus 2020
-------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.all;
use work.log2_pkg.all;
use IEEE.NUMERIC_STD.all;-- dont use
-- use ieee.std_logic_unsigned.all;
-- use ieee.std_logic_arith.conv_std_logic_vector;

entity icap_controller is
   generic
     (
     total_frames                 : integer := 5153;
     words_per_frame              : integer := 101;
     bits_per_word                : integer := 32;
     dummy_frames                 : integer := 1;
     pipeline_words               : integer := 0;
     device_idcode                : std_logic_vector(31 downto 0) := x"13722093";
     frame_addr_width             : integer := 26;
     max_frames_per_group         : integer := 64;
     sync_retries                 : integer := 2;
     config_reg_access            : boolean := false
     );
   port
     (
     clk                          : in  std_logic;
     reset                        : in  std_logic;
     -- ICAP primitive Interface
     icap_csn                     : out std_logic;
     icap_rd_wrn                  : out std_logic;
     icap_wrdata                  : out std_logic_vector(bits_per_word-1 downto 0);
     icap_rddata                  : in  std_logic_vector(bits_per_word-1 downto 0);
     icap_ready                   : in  std_logic;
     icap_clk                     : out std_logic;
     -- ICAP Controller Interface
     start                        : in  std_logic;
     stop                         : in  std_logic;
     write_command                : in  std_logic;
     register_access              : in  std_logic;
     desync                       : in  std_logic;
     busy                         : out std_logic;
     synced                       : out std_logic;
     data_in_fetch                : out std_logic;
     data_out_valid               : out std_logic;
     frame_addr                   : in  std_logic_vector(frame_addr_width-1 downto 0);
     num_of_frames                : in  std_logic_vector(log2(total_frames)-1 downto 0);
     current_frame_index          : out std_logic_vector(log2(total_frames)-1 downto 0);
     current_word_index           : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     word_in                      : in  std_logic_vector(bits_per_word-1 downto 0);
     word_out                     : out std_logic_vector(bits_per_word-1 downto 0)
     );
end icap_controller;

architecture Behavioral of icap_controller is
  -----------------------------------------------------------------------
  ------ ICAP commands constants ------
  -----------------------------------------------------------------------
  constant DUMMY_WORD : std_logic_vector(31 downto 0):= x"FFFFFFFF";
  constant NOOP_WORD : std_logic_vector(31 downto 0):= x"20000000";
  constant SYNC_WORD : std_logic_vector(31 downto 0):= x"AA995566";
  constant BUS_DETECT_1 : std_logic_vector(31 downto 0):= x"000000BB";
  constant BUS_DETECT_2 : std_logic_vector(31 downto 0):= x"11220044";

  constant DESYNC_COMMAND : std_logic_vector(31 downto 0):= x"0000000D";
  constant SHUTDOWN_COMMAND : std_logic_vector(31 downto 0):= x"0000000B";
  constant START_COMMAND : std_logic_vector(31 downto 0):= x"00000005";
  constant RCRC_COMMAND : std_logic_vector(31 downto 0):= x"00000007";
  constant RCFG_COMMAND : std_logic_vector(31 downto 0):= x"00000004";
  constant WCFG_COMMAND : std_logic_vector(31 downto 0):= x"00000001";
  constant READ_REGISTER_WORD : std_logic_vector(11 downto 0):= x"280";
  constant READ_REGISTER_MODE_1 : std_logic_vector(11 downto 0):= x"001";
  constant WRITE_REGISTER_WORD : std_logic_vector(11 downto 0):= x"300";
  constant WRITE_REGISTER_MODE_1 : std_logic_vector(11 downto 0):= x"001";

  constant CMD_REGISTER : std_logic_vector(7 downto 0):= X"08";
  constant IDCODE_REGISTER : std_logic_vector(7 downto 0):= X"18";
  constant STAT_REGISTER : std_logic_vector(7 downto 0):= X"0B";
  constant FAR_REGISTER : std_logic_vector(7 downto 0):= X"02";
  constant FDRO_REGISTER : std_logic_vector(7 downto 0):= X"06";
  constant FDRI_REGISTER : std_logic_vector(7 downto 0):= X"04";

  -----------------------------------------------------------------------
  ------ Main state types ------
  -----------------------------------------------------------------------

  TYPE State_MBOOT_type IS (MBOOT_IDLE, MBOOT_SYNC,MBOOT_IDLE_SYNCED, MBOOT_READ, MBOOT_WRITE,MBOOT_DESYNC,MBOOT_READ_FRAMES, MBOOT_WRITE_FRAMES,MBOOT_FAILED);
  TYPE State_WRITE_FRAME_type IS (Go_to_IDCODE_REGISTER,Write_IDCODE,Go_to_FAR_REGISTER,Write_FAR_Address,Go_to_CMD_REGISTER,Write_WCFG_COMMAND,Go_to_FDRI_REGISTER,Write_word_pos,Write_Frame,Write_Dummy,Switch_MBOOT_state,Abort,FINISH_SEQ);
  TYPE State_READ_FRAME_type IS (Go_to_FAR_REGISTER,Write_FAR_Address,Go_to_CMD_REGISTER,Write_RCFG_COMMAND,Go_to_FDRO_REGISTER,Write_word_pos,Switch_To_Read,Read_Dummy,Read_Frame,Switch_To_Write,Abort,Switch_MBOOT_state,FINISH_SEQ);

  -----------------------------------------------------------------------
  ------ Other types  ------
  -----------------------------------------------------------------------
  type icape_output_t is record --used for better readability
   CSIB : std_logic;
   RDWRB : std_logic;
   WORD : std_logic_vector(bits_per_word-1 downto 0);
  end record;

  -----------------------------------------------------------------------
  ------ Functions  ------
  -----------------------------------------------------------------------

  pure function rev_f(v : std_logic_vector(31 downto 0))--reversing 8 bits every 8 bits
    return std_logic_vector is --it is requered to properly read and write from and to the icape
     variable j_v : natural;
     variable res_v : std_logic_vector(v'range);
    begin
     for I in v'range loop
      j_v := (7-(I mod 8)) + (I/8)*8;
      res_v(j_v) := v(I);
     end loop;
     return res_v;
    end rev_f;


  -----------------------------------------------------------------------
  ------ internal signals  ------
  -----------------------------------------------------------------------

  signal desync_available : std_logic:='1';

  signal sync_retries_counter,next_sync_retries_counter : integer;

  signal State_MBOOT, next_State_MBOOT                  : State_MBOOT_type       := MBOOT_IDLE;
  signal State_Write_Frame, next_State_Write_Frame      : State_WRITE_FRAME_type := Go_to_IDCODE_REGISTER;
  signal State_Read_Frame, next_State_Read_Frame        : State_READ_FRAME_type  := Go_to_FAR_REGISTER;
  -- counter_countdown
  signal State, Next_state  : integer                := 0;--sequence_counter



  signal Far_address :std_logic_vector(25 downto 0);
  signal word_count_to_read,word_count_to_read_i:std_logic_vector(23 downto 0);

  signal num_of_frames_l:integer := 0;
  signal address_of_word_of_frame_i  : integer := 0;
  signal word_index,next_word_index : integer  := 0;

  signal frame_index,next_frame_index: integer := 0;

  signal icape_output : icape_output_t;
  signal Output_r : std_logic_vector(bits_per_word-1 downto 0);

  signal out_valid        : std_logic;

  attribute mark_debug                                                   : string;
  attribute mark_debug of Start,stop,frame_index,current_frame_index,
            State,icape_output, Output_r ,synced,Far_address,
            State_MBOOT,State_Read_Frame,State_Write_Frame,data_out_valid,num_of_frames_l,busy,data_in_fetch
 : signal is "true";

begin

 data_out_valid            <=out_valid;
 current_frame_index       <=std_logic_vector(to_unsigned(frame_index, current_frame_index'length));
 current_word_index  <=std_logic_vector(to_unsigned(address_of_word_of_frame_i, current_word_index'length));

 icap_csn<=icape_output.CSIB;
 icap_rd_wrn<=icape_output.RDWRB;
 icap_wrdata<=rev_f(icape_output.WORD);--fix
 Output_r <= rev_f(icap_rddata);
 icap_clk <= clk;
 process(CLK)--naming
 begin
  if rising_edge(CLK) then
   if reset ='1' then
    State_MBOOT        <= MBOOT_IDLE;
    State_Read_Frame   <= Go_to_FAR_REGISTER;
    State_Write_Frame  <= Go_to_IDCODE_REGISTER;
    State              <= 0;
    frame_index        <= 0;
    sync_retries_counter <= sync_retries;
   else
    State_MBOOT        <= next_State_MBOOT;
    State_Read_Frame   <= next_State_Read_Frame;
    State_Write_Frame  <= next_State_Write_Frame;
    State              <= next_State;
    frame_index        <= next_frame_index;
    sync_retries_counter <= next_sync_retries_counter;
   end if;
  end if;
 end process;
 --naming
 process(State_MBOOT,State_Read_Frame,State_Write_Frame,state,next_State_MBOOT,next_State_Read_Frame,next_State_Write_Frame,next_state,Start,Output_r)
 begin
  next_State_MBOOT       <= State_MBOOT;
  next_State_Read_Frame  <= State_Read_Frame;
  next_State_Write_Frame <= State_Write_Frame;
  next_State             <= State;
  next_frame_index       <= frame_index;

  case State_MBOOT is
   -- FAILED_SYNC state --
   when MBOOT_FAILED =>
    next_State_MBOOT <= MBOOT_FAILED;
   -- UNSYNCED state --
   when MBOOT_IDLE =>
    next_State <= 0;
    if start = '1' and icap_ready='1' and Output_r(3 downto 0) = "1001" then
     next_sync_retries_counter<=sync_retries;-- move it down
     next_State_MBOOT <= MBOOT_SYNC;
    end if;
   -- SYNC_SEQUENCE state --
   when MBOOT_SYNC =>
    case State is
     when 0 =>
      next_State <= 1;
     when 1 =>
      next_State <= 2;
     when 2 =>
      next_State <= 3;
     when 3 =>
      next_State <= 4;
     when 4 =>
      next_State <= 0;
      if Output_r(3 downto 0) = "1011" then  --No abort ,no readback ,sync word received , no configuration error
       next_State_MBOOT <= MBOOT_IDLE_SYNCED;
      --elsif sync_retries_counter = 0 then
      -- next_State_MBOOT <= MBOOT_FAILED;
      --else
      -- next_sync_retries_counter<=sync_retries_counter-1; -- move it down
      end if;
     when others =>
      next_State       <= 0;
      next_State_MBOOT <= MBOOT_IDLE;
    end case;
   -- SYNCED state --
   when MBOOT_IDLE_SYNCED =>
    if desync='1' and desync_available='1' then
     next_State_MBOOT <= MBOOT_DESYNC;
    elsif Output_r(3 downto 0) /= "1011" then  --No abort ,no readback ,sync word received , no configuration error
     if start = '1' then
      next_State_MBOOT <= MBOOT_SYNC;
     end if;
    elsif Start='1' then
     if write_command ='0' then
      next_State_MBOOT <= MBOOT_READ_FRAMES;
     elsif write_command ='1' then
      next_State_MBOOT <= MBOOT_WRITE_FRAMES;
     end if;
    end if;
   -- READ_FRAMES_SEQUENCE state --
   when MBOOT_READ_FRAMES =>
     case State_READ_FRAME is
       when Go_to_FAR_REGISTER =>
         next_State_READ_FRAME <= Write_FAR_Address;
       when Write_FAR_Address =>
         next_State_READ_FRAME <= Go_to_CMD_REGISTER;
       when Go_to_CMD_REGISTER =>
         next_State_READ_FRAME <= Write_RCFG_COMMAND;
       when Write_RCFG_COMMAND =>
         next_State_READ_FRAME <= Go_to_FDRO_REGISTER;
       when Go_to_FDRO_REGISTER =>
         next_State_READ_FRAME <= Write_word_pos;
       when Write_word_pos =>
         next_State_READ_FRAME <= Switch_To_Read;
       when Switch_To_Read =>
         case State is
           when 0 =>
             next_State <= 1;
           when 1 =>
             next_State <= 2;
           when 2 =>
             next_State <= 3;
           when 3 =>
             next_State <= 4;
           when 4 =>
             next_State_READ_FRAME <= Read_Dummy;
             next_State            <= 0;
           when others =>
             next_State_MBOOT      <= MBOOT_DESYNC;
             next_State            <= 0;
             next_State_READ_FRAME <= Go_to_FAR_REGISTER;
         end case;
       when Read_Dummy =>
         if State < 102 then       --101 DUMMY FRAMES +2 words (ug470 says 31 for the SelectMAP but it wouldnt align correctly)
           next_State <= State+1;
         else
           next_State            <= 0;
           next_State_READ_FRAME <= Read_Frame;
         end if;
       when Read_Frame => --DESIRED FRAME
         if stop='1' then
           next_State_READ_FRAME <= Abort;
           next_frame_index<=0;
           next_State<=0;
         elsif State < 100 then
           next_State <= State+1;
         else
           next_State <= 0;
           if frame_index < num_of_frames_l-1 then
             next_State_READ_FRAME <= Read_Frame;
             next_frame_index<=frame_index+1;
           else
             next_State_READ_FRAME <= Switch_To_Write;
             next_frame_index<=0;
           end if;
         end if;
       -- STOP_SEQUENCE state --
       when Abort =>
         case State is
           when 0 =>
             next_State <= 1;
           when 1 =>
             next_State <= 2;
           when 2 =>
             next_State <= 3;
           when 3 =>
             next_State <= 4;
           when 4 =>
             next_State_MBOOT      <= MBOOT_IDLE_SYNCED;
             next_State_READ_FRAME <= Go_to_FAR_REGISTER;
             next_State            <= 0;
           when others =>
             next_State_MBOOT      <= MBOOT_DESYNC;
             next_State            <= 0;
             next_State_READ_FRAME <= Go_to_FAR_REGISTER;
         end case;
       when Switch_To_Write =>
         case State is
           when 0 =>
             next_State <= 1;
           when 1 =>
             next_State <= 2;
           when 2 =>
             next_State <= 3;
           when 3 =>
             next_State <= 4;
           when 4 =>
             next_State_MBOOT      <= MBOOT_IDLE_SYNCED;
             next_State_READ_FRAME <= Go_to_FAR_REGISTER;
             next_State            <= 0;
           when others =>
             next_State_MBOOT      <= MBOOT_DESYNC;
             next_State            <= 0;
             next_State_READ_FRAME <= Go_to_FAR_REGISTER;
         end case;
       when others =>
         next_State_READ_FRAME <= Go_to_FAR_REGISTER;
         next_State_MBOOT      <= MBOOT_DESYNC;
         next_State            <= 0;
     end case;
   -- WRITE_FRAMES_SEQUENCE state --
   when MBOOT_WRITE_FRAMES =>
     case State_Write_Frame is
       when Go_to_IDCODE_REGISTER =>
         next_State_Write_Frame <= Write_IDCODE;
       when Write_IDCODE =>
         next_State_Write_Frame <= Go_to_FAR_REGISTER;
       when Go_to_FAR_REGISTER =>
         next_State_Write_Frame <= Write_FAR_Address;
       when Write_FAR_Address =>
         next_State_Write_Frame <= Go_to_CMD_REGISTER;
       when Go_to_CMD_REGISTER =>
         next_State_Write_Frame <= Write_WCFG_COMMAND;
       when Write_WCFG_COMMAND =>
         next_State_Write_Frame <= Go_to_FDRI_REGISTER;
       when Go_to_FDRI_REGISTER =>
         next_State             <= 0;
         next_State_Write_Frame <= Write_word_pos;
       when Write_word_pos =>
         next_State             <= 0;
         next_State_Write_Frame <= Write_Frame;
       when Write_Frame =>         --WRITE FRAME
         if State < 100 then
           next_State <= State+1;
         else
           next_State <= 0;
           if frame_index < num_of_frames_l-1 then
             next_State_Write_Frame <= Write_Frame;
             next_frame_index<=frame_index+1;
           else
             next_State_Write_Frame <= Write_Dummy;
             next_frame_index<=0;
           end if;

         end if;
       when Write_Dummy =>         --WRITE DUMMY FRAME
         if State < 101 then
           next_State <= State+1;
         else
           next_State             <= 0;
           next_State_Write_Frame <= Switch_MBOOT_state;
         end if;
       when Switch_MBOOT_state =>
         next_State_Write_Frame <= Go_to_IDCODE_REGISTER;
         next_State_MBOOT       <= MBOOT_IDLE_SYNCED;
         next_State             <= 0;
       when others =>
         next_State       <= 0;
         next_State_MBOOT <= MBOOT_DESYNC;
     end case;

   -- DESYNC_SEQUENCE state --
   when MBOOT_DESYNC =>
    case state is
     when 0 =>
      next_State <= 1;
     when 1 =>
      next_State <= 2;
     when 2 =>
      next_State <= 3;
     when 3 =>
      next_State <= 4;
     when 4 =>
      next_State <= 5;
     when 5 =>
      next_State <= 6;
     when 6 =>
      next_State       <= 0;
      next_State_MBOOT <= MBOOT_IDLE;
     when others =>
      next_State       <= 0;
      next_State_MBOOT <= MBOOT_IDLE;
    end case;
   when others =>
    next_State       <= 0;
    next_State_MBOOT <= MBOOT_IDLE;
  end case;
 end process;
 --naming
 process(CLK)
 begin
  if rising_edge(CLK) then
   out_valid     <= '0';
   word_out      <= (others=> '0');
   icape_output  <= ('0','0',NOOP_WORD);
   data_in_fetch<='0';
   case State_MBOOT is

    -- FAILED_SYNC state --
    when MBOOT_FAILED =>
     icape_output<=('0','0',DUMMY_WORD);

    -- UNSYNCED state --
    when MBOOT_IDLE =>
     icape_output<=('0','0',DUMMY_WORD);

    -- SYNC_SEQUENCE state --
    when MBOOT_SYNC =>
     case State is
      when 0 =>
       icape_output<=('0','0',DUMMY_WORD);
      when 1 =>
       icape_output<=('0','0',DUMMY_WORD);
      when 2 =>
       icape_output<=('0','0',DUMMY_WORD);
      when 3 =>
       icape_output<=('0','0',SYNC_WORD);
      when 4 =>
       icape_output<=('0','0',NOOP_WORD);
       if Output_r(3 downto 0) = "1011" then  --No abort ,no readback ,sync word received , no configuration error
        synced           <= '1';
        desync_available <= '0';
       end if;
      when others =>
       null;
     end case;

    -- SYNCED state --
    when MBOOT_IDLE_SYNCED =>
     icape_output<=('0','0',NOOP_WORD);
     Busy       <= '0';
     if Output_r(3 downto 0) /= "1011" then  --No abort ,no readback ,sync word received , no configuration error
      synced           <= '0';
     elsif Start='1' then
      Busy             <= '1';
      Far_address<=frame_addr;
      word_count_to_read<=std_logic_vector(to_unsigned(101+101*to_integer(unsigned(num_of_frames)), word_count_to_read_i'length));
      num_of_frames_l<=to_integer(unsigned(num_of_frames));
     end if;

    -- READ_FRAMES_SEQUENCE state --
    when MBOOT_READ_FRAMES =>
    Busy             <= '1';
     case State_READ_FRAME is
      when Go_to_FAR_REGISTER =>
       icape_output<=('0','0',WRITE_REGISTER_WORD & FAR_REGISTER & WRITE_REGISTER_MODE_1);
      when Write_FAR_Address =>
       icape_output<=('0','0',"000000"&Far_address);--far address ,usefull A84
      when Go_to_CMD_REGISTER =>
       icape_output<=('0','0',WRITE_REGISTER_WORD & CMD_REGISTER & WRITE_REGISTER_MODE_1);
      when Write_RCFG_COMMAND =>
       icape_output<=('0','0',RCFG_COMMAND);
      when Go_to_FDRO_REGISTER =>
       icape_output<=('0','0',READ_REGISTER_WORD& FDRO_REGISTER & x"000");
      when Write_word_pos =>
       icape_output<=('0','0',x"48"& word_count_to_read);
      when Switch_To_Read =>
       case State is
        when 0 =>
         icape_output<=('1','0',NOOP_WORD);
        when 1 =>
         icape_output<=('1','1',NOOP_WORD);
        when others =>
         icape_output<=('0','1',NOOP_WORD);
       end case;
      when Read_Dummy =>
       icape_output<=('0','1',NOOP_WORD);
      when Read_Frame => --DESIRED FRAME
       icape_output<=('0','1',NOOP_WORD);
       word_out<=output_r;
       address_of_word_of_frame_i<=state;
       out_valid<='1';
      when Switch_To_Write =>
       case State is
        when 0 =>
         icape_output<=('1','1',NOOP_WORD);
        when 1 =>
         icape_output<=('1','0',NOOP_WORD);
        when 4 =>
         icape_output<=('0','0',NOOP_WORD);
         busy <='0';
        when others =>
         icape_output<=('0','0',NOOP_WORD);

       end case;
       when Abort =>
       case State is
        when 0 =>
         icape_output<=('0','1',NOOP_WORD);
        when others =>
         icape_output<=('0','0',NOOP_WORD);
       end case;
      when others =>
       icape_output<=('1','0',NOOP_WORD);
     end case;

    -- WRITE_FRAMES_SEQUENCE state --
    when MBOOT_WRITE_FRAMES =>
    Busy             <= '1';
     case State_Write_Frame is
      when Go_to_IDCODE_REGISTER =>
       icape_output<=('0','0',WRITE_REGISTER_WORD & IDCODE_REGISTER & WRITE_REGISTER_MODE_1);
      when Write_IDCODE =>
       icape_output<=('0','0',device_idcode);
      when Go_to_FAR_REGISTER =>
       icape_output<=('0','0',WRITE_REGISTER_WORD & FAR_REGISTER & WRITE_REGISTER_MODE_1);
      when Write_FAR_Address =>
       icape_output<=('0','0',"000000"&Far_address);
      when Go_to_CMD_REGISTER =>
       icape_output<=('0','0',WRITE_REGISTER_WORD & CMD_REGISTER & WRITE_REGISTER_MODE_1);
      when Write_WCFG_COMMAND =>
       data_in_fetch<='1';           
       address_of_word_of_frame_i<=0; 
       icape_output<=('0','0',WCFG_COMMAND);
      when Go_to_FDRI_REGISTER =>
       data_in_fetch<='1';           
       address_of_word_of_frame_i<=1; 
       icape_output<=('0','0',WRITE_REGISTER_WORD& FDRI_REGISTER & x"000");
      when Write_word_pos =>
       data_in_fetch<='1';
       address_of_word_of_frame_i<=2;
       icape_output<=('0','0',x"48"&word_count_to_read);
      when Write_Frame =>         --WRITE FRAME
       data_in_fetch<='1';
       icape_output<=('0','0',word_in);
       address_of_word_of_frame_i<=state+3;
      when Write_Dummy =>         --WRITE DUMMY FRAME
       icape_output<=('0','0',DUMMY_WORD);
      when Switch_MBOOT_state =>
       icape_output<=('0','0',NOOP_WORD);
       busy <='0';
      when others =>
       icape_output<=('1','1',NOOP_WORD);
     end case;

    -- DESYNC_SEQUENCE state --
    when MBOOT_DESYNC =>
    Busy             <= '1';
     case state is
      when 0 =>
       icape_output<=('0','0',WRITE_REGISTER_WORD & CMD_REGISTER & WRITE_REGISTER_MODE_1);
      when 1 =>
       icape_output<=('0','0',DESYNC_COMMAND);
      when 2 =>
       icape_output<=('0','0',NOOP_WORD);
      when 3 =>
       icape_output<=('0','0',NOOP_WORD);
      when 4 =>
       icape_output<=('0','0',NOOP_WORD);
      when 5 =>
       icape_output<=('0','0',NOOP_WORD);
      when 6 =>
       icape_output<=('0','0',DUMMY_WORD);
       Busy             <= '0';
       synced           <= '0';
      when others =>null;
     end case;
    when others =>
      icape_output<=('1','1',DUMMY_WORD);
      Busy             <= '0';
   end case;
  end if;
 end process;

end Behavioral;
