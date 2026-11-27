---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
-- 
-- File         = algorithm_state_machine.vhd
-- 
-- Purpose      = 2D EDC Algorithm State Machine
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

entity algorithm_state_machine is
   generic
     (
     words_per_frame         : integer := 101;
     bits_per_word           : integer := 32;
     frame_addr_width        : integer := 26;
     subgroups_per_group     : integer := 2;
     max_frames_per_group    : integer := 64;
     err_corr_fifo_depth     : integer := 4
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     -- Syndromes Handler
     start_error_correction  : in  std_logic;
     err_group_address       : in  std_logic_vector(frame_addr_width-1 downto 0);
     err_frame_count         : in  std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     single_frame_in_subgr   : in  std_logic_vector(subgroups_per_group-1 downto 0);
     read_syndromes_mem      : out std_logic;
     syndromes_mem_offset    : out std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     err_frame_address       : in  std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     err_frame_synword       : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     err_frame_synbit        : in  std_logic_vector(log2(bits_per_word)-1 downto 0);
     odd_errors_in_frame     : in  std_logic;
     error_correction_done   : out std_logic;
     -- Calculated Parity Memory
     calc_word_write         : out std_logic;
     calc_word_wr_addr       : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     calc_subgroup_wr_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     calc_word_wr_data       : out std_logic_vector(bits_per_word - 1 downto 0);
     calc_word_read          : out std_logic;
     calc_word_rd_addr       : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     calc_subgroup_rd_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     calc_word_rd_data       : in  std_logic_vector(bits_per_word - 1 downto 0);
     calc_read_request       : out std_logic;
     calc_read_grant         : in  std_logic;
     -- Algorithm ICAP Interface
     err_corr_busy           : in  std_logic;
     err_corr_group_addr     : out std_logic_vector(frame_addr_width-1 downto 0);
     -- Error Correction FIFO
     err_corr_fifo_full      : in  std_logic;
     err_corr_fifo_afull     : in  std_logic;
     err_corr_fifo_dcount    : in  std_logic_vector(log2(err_corr_fifo_depth) downto 0);
     err_corr_fifo_write     : out std_logic;
     err_corr_single_frame   : out std_logic;
     err_corr_frame_address  : out std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     err_corr_frame_synword  : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     err_corr_frame_synbit   : out std_logic_vector(log2(bits_per_word)-1 downto 0)
     );
end algorithm_state_machine;

architecture rtl of algorithm_state_machine is

type state_t                           is (IDLE_S, FETCH_SYNDROME_S, CORRECT_AFTER_FETCH_S, CHECK_PARITY_S, 
                                           SCAN_SUBGROUPS_S, SCAN_SYNDROMES_S, CORRECT_AFTER_SCAN_S, 
                                           WAIT_FOR_COMPLETION_S);
signal current_state                   : state_t;
signal next_state                      : state_t;
signal frames_counter                  : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal single_frame                    : std_logic_vector(subgroups_per_group-1 downto 0);
signal fetch_in_progress               : std_logic;
signal i_read_syndromes_mem            : std_logic;
signal i_read_syndromes_mem_d          : std_logic;
signal i_read_syndromes_mem_dd         : std_logic;
signal i_syndromes_mem_offset          : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal i_syndromes_mem_offset_d        : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal i_calc_read_request             : std_logic;
signal i_err_corr_fifo_write           : std_logic;
signal i_err_corr_single_frame         : std_logic;
signal i_err_corr_frame_address        : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal i_err_corr_frame_synword        : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal i_err_corr_frame_synbit         : std_logic_vector(log2(bits_per_word)-1 downto 0);
signal parity_match                    : std_logic;
signal parity_fetched                  : std_logic;
signal check_parity_done               : std_logic;
type frames_for_scan_rddata_t          is array (subgroups_per_group-1 downto 0) of std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal frames_for_scan_rddata          : frames_for_scan_rddata_t;
signal frames_for_scan_wrdata          : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal frames_for_scan_read            : std_logic_vector(subgroups_per_group-1 downto 0);
signal i_frames_for_scan_read          : std_logic_vector(subgroups_per_group-1 downto 0);
signal frames_for_scan_write           : std_logic_vector(subgroups_per_group-1 downto 0);
signal frames_for_scan_exist           : std_logic_vector(subgroups_per_group-1 downto 0);
type frames_for_scan_count_t           is array (subgroups_per_group-1 downto 0) of std_logic_vector(log2(max_frames_per_group/subgroups_per_group) downto 0);
signal frames_for_scan_count           : frames_for_scan_count_t;
signal scan_subgroup                   : std_logic;
signal subgroup_scan_match             : std_logic;
signal subgroup_scan_pointer           : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal frame_scan_counter              : std_logic_vector(log2(max_frames_per_group/subgroups_per_group) downto 0);
signal first_syndrome_fetched          : std_logic;
signal first_syndrome_fetched_d        : std_logic;
signal first_syndrome_faddr            : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal first_syndrome_synword          : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal first_syndrome_synbit           : std_logic_vector(log2(bits_per_word)-1 downto 0);
signal syndrome_scan_match             : std_logic;
signal syndrome_scan_done              : std_logic;
signal uncorr_frames_in_subgr          : std_logic_vector(subgroups_per_group-1 downto 0);
signal last_syndrome_faddr             : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal last_syndrome_loaded            : std_logic;
signal i_error_correction_done         : std_logic;


begin

-------------------------------------------------------------------------------
-- Signal Assignments
-------------------------------------------------------------------------------
error_correction_done                  <= i_error_correction_done;
read_syndromes_mem                     <= i_read_syndromes_mem;
syndromes_mem_offset                   <= i_syndromes_mem_offset;
err_corr_frame_address                 <= i_err_corr_frame_address;
err_corr_frame_synword                 <= i_err_corr_frame_synword;
err_corr_frame_synbit                  <= i_err_corr_frame_synbit;
err_corr_single_frame                  <= i_err_corr_single_frame;
err_corr_fifo_write                    <= i_err_corr_fifo_write;
calc_read_request                      <= i_calc_read_request;
frames_for_scan_read_g: for i in 0 to subgroups_per_group-1 generate
  frames_for_scan_read(i)              <= i_frames_for_scan_read(i) and (not syndrome_scan_match);
end generate frames_for_scan_read_g;
            

-------------------------------------------------------------------------------
-- State Machine
-------------------------------------------------------------------------------
state_update_p:
  process(clk)
    begin
      if clk'event and clk = '1' then
        if reset = '1' then
          current_state      <= IDLE_S;
        else
          current_state      <= next_state;
        end if;
      end if;
    end process state_update_p;


state_transition_p:
  process(current_state, start_error_correction, i_read_syndromes_mem_d, err_frame_address, 
          odd_errors_in_frame, frames_counter, frames_for_scan_exist, scan_subgroup, last_syndrome_loaded,
          err_corr_fifo_full, check_parity_done, parity_match, subgroup_scan_match, syndrome_scan_done,
          syndrome_scan_match, i_err_corr_single_frame, i_err_corr_fifo_write, i_error_correction_done)
    begin

      case current_state is

        when IDLE_S =>
          -- When the start of error correction is signaled by the Syndromes Handler,
          -- it proceeds to the FETCH_SYNDROME_S state
          if start_error_correction = '1' then
            next_state       <= FETCH_SYNDROME_S;
          else
            next_state       <= IDLE_S;
          end if;


        when FETCH_SYNDROME_S =>
          -- In case of a single erroneous frame in its subgroup,  
          -- then it proceeds to the CORRECT_AFTER_FETCH_S state to load the error to the Error Correction FIFO  
          if i_read_syndromes_mem_d = '1' and 
             single_frame(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0))) = '1' then
            next_state       <= CORRECT_AFTER_FETCH_S;
          -- In case of odd MBU, then it goes to the CHECK_PARITY_S state, to fetch the corresponding parity 
          -- from the Calculated Parity Memory
          elsif i_read_syndromes_mem_d = '1' and odd_errors_in_frame = '1' then
            next_state       <= CHECK_PARITY_S;
          -- If this is the last erroneous even MBU frame in the group and frames for scan per subgroup 
          -- exist in the corresponding FIFOs, then it goes to the SCAN_SUBGROUPS_S state
          elsif i_read_syndromes_mem_d = '1' and frames_counter = 1 and frames_for_scan_exist /= 0 then 
            next_state       <= SCAN_SUBGROUPS_S;
          -- If this is the last erroneous frame in the group and it is an even MBU, 
          -- then it goes to the WAIT_FOR_COMPLETION_S state, to wait the completion of the error correction 
          elsif i_read_syndromes_mem_d = '1' and frames_counter = 1 then 
            next_state       <= WAIT_FOR_COMPLETION_S;
          else
            next_state       <= FETCH_SYNDROME_S;
          end if;


        when CORRECT_AFTER_FETCH_S =>
          -- If this was the last erroneous frame in the group and frames for scan per subgroup 
          -- exist in the corresponding FIFOs, then it goes to the SCAN_SUBGROUPS_S state
          if err_corr_fifo_full = '0' and frames_counter = 0 and frames_for_scan_exist /= 0 then 
            next_state       <= SCAN_SUBGROUPS_S;
          -- Otherwise, if this was the last erroneous frame in the group, 
          -- then it goes to the WAIT_FOR_COMPLETION_S state
          elsif err_corr_fifo_full = '0' and frames_counter = 0 then
            next_state       <= WAIT_FOR_COMPLETION_S;
          -- Otherwise, it goes to the FETCH_SYNDROME_S state to fetch the next syndrome
          elsif err_corr_fifo_full = '0' then
            next_state       <= FETCH_SYNDROME_S;
          else
            next_state       <= CORRECT_AFTER_FETCH_S;
          end if;


        when CHECK_PARITY_S =>
          -- If the parity is matched, it goes to CORRECT_AFTER_FETCH_S state
          if check_parity_done = '1' and parity_match = '1' then
            next_state       <= CORRECT_AFTER_FETCH_S;
          -- If this was the last erroneous frame in the group and frames for scan per subgroup 
          -- exist in the corresponding FIFOs, then it goes to the SCAN_SUBGROUPS_S state
          elsif check_parity_done = '1' and frames_counter = 0 and frames_for_scan_exist /= 0 then
            next_state       <= SCAN_SUBGROUPS_S;
          -- Otherwise, if this was the last erroneous frame in the group, 
          -- then it goes to the WAIT_FOR_COMPLETION_S state
          elsif check_parity_done = '1' and frames_counter = 0 then
            next_state       <= WAIT_FOR_COMPLETION_S;
          -- If there are more erroneous frames in the group, 
          -- then it goes to the FETCH_SYNDROME_S state
          elsif check_parity_done = '1' then
            next_state       <= FETCH_SYNDROME_S;
          else
            next_state       <= CHECK_PARITY_S;
          end if;


        when SCAN_SUBGROUPS_S =>
          -- If the subgroup has a last single frame, which has been loaded in the last_syndrome_faddr 
          -- then it goes to CORRECT_AFTER_SCAN_S state to correct this using parity frame
          if i_err_corr_single_frame = '1' and last_syndrome_loaded = '1' then
            next_state       <= CORRECT_AFTER_SCAN_S;
          -- If a subgroup is found with at least one frame in the corresponding FIFO 
          -- then it goes to SCAN_SYNDROMES_S state
          elsif subgroup_scan_match = '1' then
            next_state       <= SCAN_SYNDROMES_S;
          -- If there are not frames in all the subgroup FIFOs 
          -- then it goes to WAIT_FOR_COMPLETION_S state
          elsif scan_subgroup = '1' and frames_for_scan_exist = 0 then
            next_state       <= WAIT_FOR_COMPLETION_S;
          else
            next_state       <= SCAN_SUBGROUPS_S;
          end if;


        when SCAN_SYNDROMES_S =>
          -- If the current syndrome scan is completed without match, 
          -- then it goes to SCAN_SUBGROUPS_S state to find the next subgroup 
          if syndrome_scan_done = '1' and syndrome_scan_match = '0' then
            next_state       <= SCAN_SUBGROUPS_S;
          -- If the current syndrome scan is completed with match or 
          -- the current syndrome is the single one in the subgroup, 
          -- it goes to CORRECT_AFTER_SCAN_S state to correct the errors
          elsif syndrome_scan_match = '1' or (i_read_syndromes_mem_d = '1' and i_err_corr_single_frame = '1') then
            next_state       <= CORRECT_AFTER_SCAN_S;
          else
            next_state       <= SCAN_SYNDROMES_S;
          end if;


        when CORRECT_AFTER_SCAN_S =>
          -- If the current single frame or the two frames with the same syndromes 
          -- are loaded to the ERROR CORRECTION FIFO, then it goes to the SCAN_SUBGROUPS_S state
          if (i_err_corr_single_frame = '1' and err_corr_fifo_full = '0') or 
             (i_err_corr_single_frame = '0' and i_err_corr_fifo_write = '1') then 
            next_state       <= SCAN_SUBGROUPS_S;
          else
            next_state       <= CORRECT_AFTER_SCAN_S;
          end if;


        when WAIT_FOR_COMPLETION_S =>
          -- If all the frames to be corrected are written to the Configuration Memory
          -- through the ICAP I/F, then it goes to IDLE_S state.
          if i_error_correction_done = '1' then
            next_state       <= IDLE_S;
          else
            next_state       <= WAIT_FOR_COMPLETION_S;
          end if;
                

        when others =>
          next_state         <= IDLE_S;

      end case;
    end process state_transition_p;


-------------------------------------------------------------------------------
-- Control Logic
-------------------------------------------------------------------------------
control_logic_p:
  process(clk)
    begin
      if clk'event and clk = '1' then

        if reset = '1' then
          frames_counter                 <= (others => '0');
          single_frame                   <= (others => '0');
          i_syndromes_mem_offset         <= (others => '0');
          i_syndromes_mem_offset_d       <= (others => '0');
          fetch_in_progress              <= '0';
          i_read_syndromes_mem           <= '0';
          i_read_syndromes_mem_d         <= '0';
          i_read_syndromes_mem_dd        <= '0';
          i_error_correction_done        <= '0';
          err_corr_group_addr            <= (others => '0');
          i_err_corr_fifo_write          <= '0';
          i_err_corr_single_frame        <= '0';
          i_err_corr_frame_address       <= (others => '0');
          i_err_corr_frame_synword       <= (others => '0');
          i_err_corr_frame_synbit        <= (others => '0');
          calc_word_write                <= '0';
          calc_word_wr_addr              <= (others => '0');
          calc_subgroup_wr_addr          <= (others => '0');
          calc_word_wr_data              <= (others => '0');
          calc_word_read                 <= '0';
          calc_word_rd_addr              <= (others => '0');
          calc_subgroup_rd_addr          <= (others => '0');
          i_calc_read_request            <= '0';
          parity_fetched                 <= '0';
          parity_match                   <= '0';
          check_parity_done              <= '0';
          frames_for_scan_write          <= (others => '0');
          frames_for_scan_exist          <= (others => '0');
          i_frames_for_scan_read         <= (others => '0');
          frames_for_scan_wrdata         <= (others => '0');
          scan_subgroup                  <= '0';
          subgroup_scan_match            <= '0';
          subgroup_scan_pointer          <= (others => '0');
          frame_scan_counter             <= (others => '0');
          first_syndrome_fetched         <= '0';
          first_syndrome_fetched_d       <= '0';
          first_syndrome_faddr           <= (others => '0');
          first_syndrome_synword         <= (others => '0');
          first_syndrome_synbit          <= (others => '0');
          syndrome_scan_match            <= '0';
          syndrome_scan_done             <= '0';
          uncorr_frames_in_subgr         <= (others => '0');
          last_syndrome_faddr            <= (others => '0');
          last_syndrome_loaded           <= '0';
        else
          fetch_in_progress              <= '0';
          i_read_syndromes_mem           <= '0';
          i_read_syndromes_mem_d         <= i_read_syndromes_mem;
          i_read_syndromes_mem_dd        <= i_read_syndromes_mem_d;
          i_syndromes_mem_offset_d       <= i_syndromes_mem_offset;
          first_syndrome_fetched_d       <= first_syndrome_fetched;
          i_error_correction_done        <= '0';
          i_err_corr_fifo_write          <= '0';
          i_calc_read_request            <= '0';
          calc_word_read                 <= '0';
          calc_word_rd_addr              <= i_err_corr_frame_synword;
          calc_subgroup_rd_addr          <= i_err_corr_frame_address(log2(subgroups_per_group)-1 downto 0);
          calc_word_write                <= '0';
          calc_word_wr_addr              <= i_err_corr_frame_synword;
          calc_subgroup_wr_addr          <= i_err_corr_frame_address(log2(subgroups_per_group)-1 downto 0);
          parity_fetched                 <= '0';
          check_parity_done              <= parity_fetched;
          parity_match                   <= '0';
          calc_word_wr_data              <= calc_word_rd_data;
          calc_word_wr_data(conv_integer(i_err_corr_frame_synbit)) <= '0';
          frames_for_scan_write          <= (others => '0');
          i_frames_for_scan_read         <= (others => '0');
          subgroup_scan_match            <= '0';
          syndrome_scan_match            <= '0';
          syndrome_scan_done             <= '0';



          case current_state is

            when IDLE_S =>
              err_corr_group_addr        <= err_group_address;
              frames_counter             <= err_frame_count;
              single_frame               <= single_frame_in_subgr;
              i_syndromes_mem_offset     <= (others => '0');
              i_err_corr_single_frame    <= '0';
              scan_subgroup              <= '0';
              subgroup_scan_pointer      <= (others => '0');
              frame_scan_counter         <= (others => '0');
              first_syndrome_fetched     <= '0';
              uncorr_frames_in_subgr     <= (others => '0');
              frames_for_scan_exist      <= (others => '0');
              last_syndrome_loaded       <= '0';



            when FETCH_SYNDROME_S =>
              fetch_in_progress          <= '1';

              -- If the current frame fetched is even MBU and it is not a single frame 
              -- in the subgroup, then fetch the next frame from the Syndromes Handler.
              if fetch_in_progress = '0' or 
                 (i_read_syndromes_mem_d = '1' and odd_errors_in_frame = '0' and 
                   single_frame(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0))) = '0') then
                i_read_syndromes_mem     <= '1';
              end if;

              -- If the current frame is the single frame in the subgroup,
              -- the frame is stored to the ERROR CORRECTION FIFO
              if i_read_syndromes_mem_d = '1' and 
                 single_frame(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0))) = '1' then
                i_err_corr_single_frame  <= '1';
              else
                i_err_corr_single_frame  <= '0';
              end if;

              -- In case that the current frame is even MBU and it is not a single frame
              -- the algorithm cannot correct this and asserts the uncorr_frames_in_subgr.
              if i_read_syndromes_mem_d = '1' and odd_errors_in_frame = '0' and
                 single_frame(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0))) = '0' then
                uncorr_frames_in_subgr(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0)))  <= '1';
              end if;

              if i_read_syndromes_mem_d = '1' then
                i_err_corr_frame_address <= err_frame_address;
                i_err_corr_frame_synword <= err_frame_synword;
                i_err_corr_frame_synbit  <= err_frame_synbit;
                i_syndromes_mem_offset   <= i_syndromes_mem_offset + 1;
                frames_counter           <= frames_counter - 1;
                frames_for_scan_wrdata   <= i_syndromes_mem_offset;
              end if;



            when CORRECT_AFTER_FETCH_S =>
              -- The ERROR CORRECTION FIFO is loaded with the frame to be corrected 
              -- if it has at least one entry available. 
              if err_corr_fifo_full = '0' then
                i_err_corr_fifo_write    <= '1';
              end if;



            when CHECK_PARITY_S =>
              -- Thw request signal is asserted in order to read the corresponding 
              -- parity by the Calculated Parity Memory. 
              if i_calc_read_request = '1' and calc_read_grant = '1' then
                i_calc_read_request      <= '0';
                calc_word_read           <= '0';
              elsif parity_fetched = '0' and check_parity_done = '0' then
                i_calc_read_request      <= '1';
                calc_word_read           <= '1';
              end if;

              -- The parity is fetched in case of Calculation Parity Memory grant.
              if i_calc_read_request = '1' and calc_read_grant = '1' then
                parity_fetched           <= '1';
              end if;

              -- If the current syndrome matches with the corresponding parity 
              -- then the parity bit in the Calculated Parity Memory is flipped, 
              -- otherwise, the FIFO of the corresponding subgroup, which retains 
              -- the frames for a second scan, is loaded.
              if parity_fetched = '1' and calc_word_rd_data(conv_integer(i_err_corr_frame_synbit)) = '1' then
                calc_word_write          <= '1';
              end if;
              if parity_fetched = '1' and calc_word_rd_data(conv_integer(i_err_corr_frame_synbit)) = '0' then
                frames_for_scan_write(conv_integer(i_err_corr_frame_address(log2(subgroups_per_group)-1 downto 0))) <= '1';
                frames_for_scan_exist(conv_integer(i_err_corr_frame_address(log2(subgroups_per_group)-1 downto 0))) <= '1';
              end if;

              -- If the corresponding parity bit is equal to '1' then the parity_match is asserted 
              parity_match               <= calc_word_rd_data(conv_integer(i_err_corr_frame_synbit));



            when SCAN_SUBGROUPS_S =>
              scan_subgroup              <= '1';
              fetch_in_progress          <= '0';
              first_syndrome_fetched     <= '0';

              if scan_subgroup = '1' then
                -- The subgroup_scan_pointer retains the current subgroup to be scanned.
                -- If the corresponding subgroup FIFO contains frames to be scanned or 
                -- it contains one frame and there are not uncorrected frames in this subgroup 
                -- then there are frames in this subgroup to correct, otherwise
                -- the subgroup_scan_pointer increases by 1 to check the next subgroup.
                if frames_for_scan_count(conv_integer(subgroup_scan_pointer)) > 1 or
                   (uncorr_frames_in_subgr(conv_integer(subgroup_scan_pointer)) = '0' and
                    ((frames_for_scan_count(conv_integer(subgroup_scan_pointer)) = 1 and last_syndrome_loaded = '0') or 
                     (frames_for_scan_count(conv_integer(subgroup_scan_pointer)) = 0 and last_syndrome_loaded = '1'))) then
                  subgroup_scan_match    <= '1';
                  frame_scan_counter     <= frames_for_scan_count(conv_integer(subgroup_scan_pointer));
                elsif subgroup_scan_pointer /= subgroups_per_group - 1 then
                  subgroup_scan_pointer  <= subgroup_scan_pointer + 1;
                end if; 

                -- One signal per subgroup signals if there are frames in the corresponfing FIFO or not
                for i in 0 to subgroups_per_group - 1 loop
                  if frames_for_scan_count(i) = 0 then
                    frames_for_scan_exist(i) <= '0';
                  else
                    frames_for_scan_exist(i) <= '1';
                  end if;
                end loop;

                -- If there is one frame in the subgroup FIFO and no uncorrected frames until now, 
                -- then the frame can be corrected using the current parity in the Calculated Parity Memory.
                if uncorr_frames_in_subgr(conv_integer(subgroup_scan_pointer)) = '0' and
                   ((frames_for_scan_count(conv_integer(subgroup_scan_pointer)) = 1 and last_syndrome_loaded = '0') or 
                    (frames_for_scan_count(conv_integer(subgroup_scan_pointer)) = 0 and last_syndrome_loaded = '1')) then 
                  i_err_corr_single_frame<= '1';
                else
                  i_err_corr_single_frame<= '0';
                end if;

                -- If the subgroup FIFO contains one frame but there are uncorrected frames 
                -- in this subgroup as a result of the first algorithm phase (even MBU & no single frame)
                -- then a read to the correponding FIFO is performed to clear it
                if i_frames_for_scan_read(conv_integer(subgroup_scan_pointer)) = '0' and 
                   frames_for_scan_count(conv_integer(subgroup_scan_pointer)) = 1 and 
                   (last_syndrome_loaded = '1' or uncorr_frames_in_subgr(conv_integer(subgroup_scan_pointer)) = '1') then
                  i_frames_for_scan_read(conv_integer(subgroup_scan_pointer)) <= '1';
                end if;

              end if;

              -- If a subgroup match is found, the Syndromes Memory address is loaded
              -- from the first entry of the corresponding subgroup FIFO. 
              if subgroup_scan_match = '1' then
                i_syndromes_mem_offset   <= frames_for_scan_rddata(conv_integer(subgroup_scan_pointer));
              end if;

              -- If the current subgroup FIFO contains one frame which has been already checked 
              -- with the frame loaded in the last_syndrome_faddr, then these frame cannot be corrected
              if frames_for_scan_count(conv_integer(subgroup_scan_pointer)) = 1 and last_syndrome_loaded = '1' then
                uncorr_frames_in_subgr(conv_integer(subgroup_scan_pointer))  <= '1';
              end if;



            when SCAN_SYNDROMES_S =>
              fetch_in_progress          <= '1';
              scan_subgroup              <= '0';

              -- The Syndromes Memory is read with the pointer which is retained in the corresponding subgroup FIFO
              if fetch_in_progress = '0' or 
                 (i_read_syndromes_mem_d = '1' and i_err_corr_single_frame = '0' and frame_scan_counter /= 0) then
                i_read_syndromes_mem     <= '1';
                i_frames_for_scan_read(conv_integer(subgroup_scan_pointer)) <= '1';
              end if;

              -- The frame_scan_counter indicates the number of frames 
              -- to be scanned until match is found
              if i_read_syndromes_mem = '1' then
                frame_scan_counter       <= frame_scan_counter - 1;
              end if;

              -- The current entry of the Syndromes Memory is loaded 
              -- in the Error Correction FIFO inputs. 
              if i_read_syndromes_mem_d = '1' then
                i_err_corr_frame_address <= err_frame_address;
                i_err_corr_frame_synword <= err_frame_synword;
                i_err_corr_frame_synbit  <= err_frame_synbit;
                first_syndrome_fetched   <= '1';
              end if;

              -- The first entry fetched by the Syndromes Memory is loaded 
              -- to a register until match is found. In case of two syndromes matching,
              -- they are going to be loaded in the Error Correction FIFO
              if i_read_syndromes_mem_d = '1' and first_syndrome_fetched = '0' then
                first_syndrome_faddr     <= err_frame_address;
                first_syndrome_synword   <= err_frame_synword;
                first_syndrome_synbit    <= err_frame_synbit;
              end if;

              -- The Syndromes Memory offset address is loaded when 
              -- the previous read is completed, there are frames to be scanned,
              -- there is no match yet and this is not a single frame in subgroup
              if i_read_syndromes_mem_d = '1' and i_err_corr_single_frame = '0' and 
                 syndrome_scan_match = '0' and frame_scan_counter /= 0 then
                i_syndromes_mem_offset   <= frames_for_scan_rddata(conv_integer(subgroup_scan_pointer));
              end if;

              -- The scan is matched when the current syndrome (word and bit position) 
              -- is equal to the first fetched syndrome 
              if i_read_syndromes_mem_d = '1' and first_syndrome_fetched = '1' and 
                 err_frame_synword = first_syndrome_synword and err_frame_synbit = first_syndrome_synbit then
                syndrome_scan_match      <= '1';
              end if;

              -- If there is not frames to be compared with the first syndrome fetched 
              -- then the scan is completed
              if i_read_syndromes_mem_d = '1' and frame_scan_counter = 0 then
                syndrome_scan_done       <= '1';
              end if;

              -- If the current syndrome is not equal to the first syndrome fetched 
              -- then it is written back to the FIFO in order to be used in the nexrt scan cycle 
              if i_read_syndromes_mem_dd = '1' and syndrome_scan_match = '0' and first_syndrome_fetched_d = '1' then
                frames_for_scan_write(conv_integer(subgroup_scan_pointer)) <= '1';
                frames_for_scan_wrdata   <= i_syndromes_mem_offset_d;
              end if;

              -- In case that the syndrome scan is completed without match and there have already been 
              -- loaded a frame in the last_syndrome_faddr in order to be checked if it is the last single 
              -- frame in the subgroup then the algorithm cannot correct this and asserts the uncorr_frames_in_subgr
              if syndrome_scan_done = '1' and syndrome_scan_match = '0' and last_syndrome_loaded = '1' then
                uncorr_frames_in_subgr(conv_integer(subgroup_scan_pointer))  <= '1';
              end if;

              -- If the syndrome scan is completed without match then the last_syndrome_loaded
              -- is asserted to indicate that the last_syndrome_faddr contains valid value.
              -- At the end of the scan, if all the syndromes are matched and the last_syndrome_faddr
              -- contains a single frame in the subgroup which can be corrected using parity frame
              if syndrome_scan_done = '1' and syndrome_scan_match = '0' then
                last_syndrome_loaded     <= '1';
              end if;

              -- The last_syndrome_faddr is loaded if it is not loaded yet.
              if i_read_syndromes_mem_d = '1' and first_syndrome_fetched = '0' and last_syndrome_loaded = '0' then
                last_syndrome_faddr      <= err_frame_address;
              end if;



            when CORRECT_AFTER_SCAN_S =>
              first_syndrome_fetched     <= '0';

              -- If this is a single frame to be corrected, 
              -- then the Error Correction FIFO write is asserted if the FIFO is not full 
              if i_err_corr_single_frame = '1' and err_corr_fifo_full = '0' then
                i_err_corr_fifo_write    <= '1';
              -- Otherwise, if two frames with the same syndromes are going to be corrected, 
              -- then the Error Correction FIFO write is asserted twice 
              -- if the FIFO is not almost full (the FIFO has at least two empty entries). 
              elsif i_err_corr_single_frame = '0' and err_corr_fifo_afull = '0' then
                i_err_corr_fifo_write    <= '1';
              elsif i_err_corr_single_frame = '0' and i_err_corr_fifo_write = '1' then
                i_err_corr_fifo_write    <= '1';
              end if;

              if i_err_corr_fifo_write = '1' then
                i_err_corr_frame_address <= first_syndrome_faddr;
                i_err_corr_frame_synword <= first_syndrome_synword;
                i_err_corr_frame_synbit  <= first_syndrome_synbit;
              end if;

              if i_err_corr_single_frame = '1' and last_syndrome_loaded = '1' then
                i_err_corr_frame_address <= last_syndrome_faddr;
              end if;

              if i_err_corr_single_frame = '1' then
                last_syndrome_loaded     <= '0';
              end if;


 
            when WAIT_FOR_COMPLETION_S =>
              -- If all the frames to be corrected are written to the Configuration Memory
              -- through the ICAP I/F, then the error_correction_done is asserted to the 
              -- Syndromes Handler. 
              if err_corr_busy = '0' and i_err_corr_fifo_write = '0' and err_corr_fifo_dcount = 0 then
                i_error_correction_done  <= '1';
              end if;


            end case;

        end if;
      end if;
    end process control_logic_p;


-------------------------------------------------------------------------------
-- A FIFO per subgroup is instantiated for the 2nd phase of the algorithm 
-- (syndromes matching). Each FIFO has depth equal to the max frames per subgroup.
-------------------------------------------------------------------------------
frames_for_scan_g: for i in 0 to subgroups_per_group-1 generate
  frames_subgr_fifo: entity work.fwft_fifo
    generic map
      (
      async_reset            => false,
      sync_reset             => true,
      width                  => log2(max_frames_per_group),
      depth                  => max_frames_per_group/subgroups_per_group,
      progfull_threshold     => max_frames_per_group/subgroups_per_group-1,
      progfull_threshold2    => max_frames_per_group/subgroups_per_group-1,
      progempty_threshold    => 1
      )
    port map
      (
      clk                    => clk,
      areset_n               => '1',
      sreset                 => reset,
      write_mem              => frames_for_scan_write(i),
      read_mem               => frames_for_scan_read(i),
      data_in                => frames_for_scan_wrdata,
      data_out               => frames_for_scan_rddata(i),
      data_count             => frames_for_scan_count(i),
      empty                  => open,
      full                   => open,
      progempty              => open,
      progfull               => open,
      progfull2              => open
      );
end generate frames_for_scan_g;


end rtl;
