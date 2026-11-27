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
     -- Rev. 1.17 (D2): raw 13-bit syndrome of the entry being read
     err_frame_syndrome      : in  std_logic_vector(log2(words_per_frame)+log2(bits_per_word) downto 0);
     error_correction_done   : out std_logic;
     sm_dbg                  : out std_logic_vector(3 downto 0);
     -- Rev. 1.17 (D2), observation only: one pulse per subgroup refused by the
     -- syndrome-consistency check, a 4-bit wrapping count of them, and a
     -- sticky flag (cleared by reset)
     veto_pulse              : out std_logic;
     veto_count              : out std_logic_vector(3 downto 0);
     veto_sticky             : out std_logic;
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
                                           WAIT_FOR_COMPLETION_S,
                                           VERIFY_SYN_S, VERIFY_PAR_S);  -- Rev. 1.17, appended (sm_dbg codes 8, 9)
signal current_state                   : state_t;
-- 2026 hardening: recover from SEU-induced illegal FSM states (Vivado synthesis attr).
attribute fsm_safe_state : string;
attribute fsm_safe_state of current_state : signal is "reset_state";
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
-- Rev. 1.17 (D2) syndrome-consistency veto ----------------------------------
-- The Frame-ECC code is linear and every golden frame has syndrome zero, so
-- the syndrome a frame raises is the syndrome of its error pattern, and the
-- syndrome of the subgroup parity difference calc[sg] (= XOR of the error
-- patterns of ALL frames of the subgroup, as read by the compare pass) is the
-- XOR of the syndromes of all of them. If the stored entries are the complete
-- and current list, that equals the XOR of the stored syndromes of the
-- subgroup's entries - whatever their multiplicities. Before the first entry
-- is processed the state machine therefore
--   VERIFY_SYN_S  reads every entry once and XORs the raw syndromes per
--                 subgroup (vfy_sig);
--   VERIFY_PAR_S  streams the 101 words of calc[sg] of every subgroup that
--                 holds entries through fecc_word_syn and compares.
-- A subgroup that fails is vetoed: none of its entries can reach the Error
-- Correction FIFO (single flag dropped, odd flag masked -> the existing
-- "even, not single" branch), so the ICAP is not even requested for them and
-- an episode in which nothing else is written stays write-less for the
-- mark-and-skip logic in scrubber_ip. Other subgroups are independent and
-- proceed. Cost: 2 cycles per entry + ~110 cycles per subgroup with entries.
type vfy_sig_t                         is array (subgroups_per_group-1 downto 0) of std_logic_vector(log2(words_per_frame)+log2(bits_per_word) downto 0);
signal vfy_sig                         : vfy_sig_t;
signal vfy_has                         : std_logic_vector(subgroups_per_group-1 downto 0);
signal sg_veto                         : std_logic_vector(subgroups_per_group-1 downto 0);
signal vfy_cnt                         : std_logic_vector(log2(max_frames_per_group)-1 downto 0);
signal vfy_run                         : std_logic;
signal vfy_syn_done                    : std_logic;
signal vfy_par_done                    : std_logic;
signal vfy_ph                          : std_logic_vector(1 downto 0);
signal vfy_sg                          : std_logic_vector(log2(subgroups_per_group)-1 downto 0);
signal vfy_addr                        : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal vfy_didx                        : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal vfy_v                           : std_logic_vector(1 downto 0);
signal vfy_acc                         : std_logic_vector(log2(words_per_frame)+log2(bits_per_word) downto 0);
signal odd_eff                         : std_logic;
signal parity_fallback                 : std_logic;
signal i_veto_pulse                    : std_logic;
signal i_veto_count                    : std_logic_vector(3 downto 0) := (others => '0');
signal i_veto_sticky                   : std_logic;

-- Contribution of word widx of a 101-word frame to the 13-bit 7-series
-- Frame-ECC syndrome (linear in d). Data bit (w,b) has Hamming position
-- (w + 25|26|27) & b for w <= 6 | 7..37 | >= 38 (positions 0x400 and 0x800
-- belong to check bits, hence the two skips); word 50 bits 11:0 are the
-- Hamming check bits (bit n -> 2**n), bit 12 the overall parity bit; s(12) is
-- the parity of all 32 bits. Same arithmetic as the reference encoder
-- campaign/2026-11-23_audit/repro/syndrome_check.py. Hardware: six 32-input
-- XOR trees (five position bits and the word parity) and a 7-bit constant
-- select; the 13-bit accumulator is vfy_acc.
function fecc_word_syn(widx : std_logic_vector; d : std_logic_vector) return std_logic_vector is
  variable w  : integer range 0 to 127;
  variable dm : std_logic_vector(31 downto 0);
  variable s  : std_logic_vector(12 downto 0);
  variable p  : std_logic;
begin
  w  := conv_integer(widx);
  dm := d;
  if w = 50 then
    dm(12 downto 0) := (others => '0');
  end if;
  s := (others => '0');
  p := '0';
  for b in 0 to 31 loop
    if dm(b) = '1' then
      s(4 downto 0) := s(4 downto 0) xor conv_std_logic_vector(b, 5);
      p := not p;
    end if;
  end loop;
  if p = '1' then
    if w <= 6 then
      s(11 downto 5) := conv_std_logic_vector(w + 25, 7);
    elsif w <= 37 then
      s(11 downto 5) := conv_std_logic_vector(w + 26, 7);
    else
      s(11 downto 5) := conv_std_logic_vector(w + 27, 7);
    end if;
  end if;
  s(12) := p;
  if w = 50 then
    s(11 downto 0) := s(11 downto 0) xor d(11 downto 0);
    for b in 0 to 12 loop
      s(12) := s(12) xor d(b);
    end loop;
  end if;
  return s;
end function;

attribute mark_debug                                                                                                                                                                                                                 : string;
  attribute mark_debug of err_corr_fifo_full,err_corr_fifo_afull,err_corr_fifo_dcount,err_corr_fifo_write,err_corr_single_frame,err_corr_frame_address,err_corr_frame_synword,err_corr_frame_synbit,frames_counter: signal is "true";
begin

-------------------------------------------------------------------------------
-- Signal Assignments
-------------------------------------------------------------------------------
error_correction_done                  <= i_error_correction_done;
sm_dbg                                 <= conv_std_logic_vector(state_t'pos(current_state), 4);
read_syndromes_mem                     <= i_read_syndromes_mem;
syndromes_mem_offset                   <= i_syndromes_mem_offset;
err_corr_frame_address                 <= i_err_corr_frame_address;
err_corr_frame_synword                 <= i_err_corr_frame_synword;
err_corr_frame_synbit                  <= i_err_corr_frame_synbit;
err_corr_single_frame                  <= i_err_corr_single_frame;
err_corr_fifo_write                    <= i_err_corr_fifo_write;
calc_read_request                      <= i_calc_read_request;
-- Rev. 1.17: an entry of a vetoed subgroup has no usable location
odd_eff                                <= odd_errors_in_frame and
                                          (not sg_veto(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0))));
veto_pulse                             <= i_veto_pulse;
veto_count                             <= i_veto_count;
veto_sticky                            <= i_veto_sticky;
frames_for_scan_read_g: for i in 0 to subgroups_per_group-1 generate
  frames_for_scan_read(i)              <= i_frames_for_scan_read(i) and (not syndrome_scan_match);
end generate frames_for_scan_read_g;
            

-------------------------------------------------------------------------------
-- State Machine
-------------------------------------------------------------------------------
-- synthesis translate_off
sm_dbg_p: process(clk)
  variable last : state_t := IDLE_S;
begin
  if rising_edge(clk) then
    if current_state /= last then
      report "SMDBG state -> " & state_t'image(current_state)
           & " (efa=" & integer'image(conv_integer(err_frame_address))
           & " frames_ctr=" & integer'image(conv_integer(frames_counter)) & ")";
      last := current_state;
    end if;
    if i_err_corr_fifo_write='1' then
      report "SMDBG corr-fifo write: frame=" & integer'image(conv_integer(i_err_corr_frame_address))
           & " word=" & integer'image(conv_integer(i_err_corr_frame_synword))
           & " bit=" & integer'image(conv_integer(i_err_corr_frame_synbit))
           & " single=" & std_logic'image(i_err_corr_single_frame);
    end if;
  end if;
end process;
-- synthesis translate_on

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
          odd_eff, single_frame, vfy_syn_done, vfy_par_done, parity_fallback, frames_counter, frames_for_scan_exist, scan_subgroup, last_syndrome_loaded,
          err_corr_fifo_full, check_parity_done, parity_match, subgroup_scan_match, syndrome_scan_done,
          syndrome_scan_match, i_err_corr_single_frame, i_err_corr_fifo_write, i_error_correction_done)
    begin

      case current_state is

        when IDLE_S =>
          -- When the start of error correction is signaled by the Syndromes Handler,
          -- it proceeds to the FETCH_SYNDROME_S state
          -- Rev. 1.17: through the two verify states first
          if start_error_correction = '1' then
            next_state       <= VERIFY_SYN_S;
          else
            next_state       <= IDLE_S;
          end if;


        when VERIFY_SYN_S =>
          if vfy_syn_done = '1' then
            next_state       <= VERIFY_PAR_S;
          else
            next_state       <= VERIFY_SYN_S;
          end if;


        when VERIFY_PAR_S =>
          if vfy_par_done = '1' then
            next_state       <= FETCH_SYNDROME_S;
          else
            next_state       <= VERIFY_PAR_S;
          end if;


        when FETCH_SYNDROME_S =>
          -- Rev. 1.17: order of the first two branches swapped. An entry whose
          -- syndrome locates one bit goes to CHECK_PARITY_S even when it is the
          -- single erroneous frame of its subgroup: if the parity bit at that
          -- position is set, only that bit is written (CORRECT_SBU_S), so
          -- nothing another frame may have left in the subgroup parity can be
          -- copied into this frame. Whole-frame parity reconstruction remains
          -- for syndromes without a location and for a located syndrome the
          -- parity does not confirm (see CHECK_PARITY_S).
          if i_read_syndromes_mem_d = '1' and odd_eff = '1' then
            next_state       <= CHECK_PARITY_S;
          -- In case of a single erroneous frame in its subgroup,  
          -- then it proceeds to the CORRECT_AFTER_FETCH_S state to load the error to the Error Correction FIFO  
          elsif i_read_syndromes_mem_d = '1' and 
             single_frame(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0))) = '1' then
            next_state       <= CORRECT_AFTER_FETCH_S;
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
          -- (Rev. 1.17: also for the parity fallback of a single frame)
          if check_parity_done = '1' and (parity_match = '1' or parity_fallback = '1') then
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
          vfy_sig                        <= (others => (others => '0'));
          vfy_has                        <= (others => '0');
          sg_veto                        <= (others => '0');
          vfy_cnt                        <= (others => '0');
          vfy_run                        <= '0';
          vfy_syn_done                   <= '0';
          vfy_par_done                   <= '0';
          vfy_ph                         <= (others => '0');
          vfy_sg                         <= (others => '0');
          vfy_addr                       <= (others => '0');
          vfy_didx                       <= (others => '0');
          vfy_v                          <= (others => '0');
          vfy_acc                        <= (others => '0');
          i_veto_pulse                   <= '0';
          i_veto_sticky                  <= '0';
          parity_fallback                <= '0';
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
          i_veto_pulse                   <= '0';
          parity_fallback                <= '0';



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
              -- Rev. 1.17
              vfy_sig                    <= (others => (others => '0'));
              vfy_has                    <= (others => '0');
              sg_veto                    <= (others => '0');
              vfy_cnt                    <= err_frame_count;
              vfy_run                    <= '0';
              vfy_syn_done               <= '0';
              vfy_par_done               <= '0';
              vfy_ph                     <= (others => '0');
              vfy_sg                     <= (others => '0');
              vfy_v                      <= (others => '0');



            when VERIFY_SYN_S =>
              -- Rev. 1.17: one pass over the group's entries (same read
              -- handshake as FETCH_SYNDROME_S, two cycles per entry)
              vfy_run                    <= '1';

              if vfy_run = '0' or (i_read_syndromes_mem_d = '1' and vfy_cnt /= 1) then
                i_read_syndromes_mem     <= '1';
              end if;

              if i_read_syndromes_mem_d = '1' then
                vfy_sig(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0)))
                                         <= vfy_sig(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0)))
                                            xor err_frame_syndrome;
                vfy_has(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0))) <= '1';
                i_syndromes_mem_offset   <= i_syndromes_mem_offset + 1;
                vfy_cnt                  <= vfy_cnt - 1;
                if vfy_cnt = 1 then
                  vfy_syn_done           <= '1';
                end if;
              end if;



            when VERIFY_PAR_S =>
              -- Rev. 1.17: syndrome of calc[sg] for every subgroup with entries
              i_syndromes_mem_offset     <= (others => '0');
              calc_word_rd_addr          <= vfy_addr;
              calc_subgroup_rd_addr      <= vfy_sg;
              vfy_v                      <= vfy_v(0) & '0';

              case vfy_ph is

                when "00" =>
                  -- next subgroup that holds entries
                  vfy_addr               <= (others => '0');
                  vfy_didx               <= (others => '0');
                  vfy_acc                <= (others => '0');
                  if vfy_par_done = '0' then
                    if vfy_has(conv_integer(vfy_sg)) = '1' then
                      vfy_ph             <= "01";
                    elsif vfy_sg = subgroups_per_group - 1 then
                      vfy_par_done       <= '1';
                    else
                      vfy_sg             <= vfy_sg + 1;
                    end if;
                  end if;

                when "01" =>
                  -- An address launched while the read grant is held is on the
                  -- memory one cycle later and its data on calc_word_rd_data
                  -- the cycle after (vfy_v marks it); vfy_didx counts the
                  -- words as they arrive.
                  i_calc_read_request    <= '1';
                  calc_word_read         <= '1';
                  if i_calc_read_request = '1' and calc_read_grant = '1' and
                     vfy_addr /= words_per_frame then
                    vfy_addr             <= vfy_addr + 1;
                    vfy_v(0)             <= '1';
                  end if;
                  if vfy_v(1) = '1' then
                    vfy_acc              <= vfy_acc xor fecc_word_syn(vfy_didx, calc_word_rd_data);
                    if vfy_didx = words_per_frame - 1 then
                      vfy_ph             <= "10";
                    else
                      vfy_didx           <= vfy_didx + 1;
                    end if;
                  end if;

                when others =>
                  -- compare with the XOR of the stored syndromes
                  if vfy_acc /= vfy_sig(conv_integer(vfy_sg)) then
                    sg_veto(conv_integer(vfy_sg))      <= '1';
                    single_frame(conv_integer(vfy_sg)) <= '0';
                    i_veto_pulse         <= '1';
                    i_veto_sticky        <= '1';
                    i_veto_count         <= i_veto_count + 1;
                    -- synthesis translate_off
                    report "SMDBG VETO subgroup " & integer'image(conv_integer(vfy_sg))
                         & ": syndrome of the parity difference = " & integer'image(conv_integer(vfy_acc))
                         & ", XOR of the stored syndromes = " & integer'image(conv_integer(vfy_sig(conv_integer(vfy_sg))))
                         & " - no write in this subgroup";
                    -- synthesis translate_on
                  end if;
                  if vfy_sg = subgroups_per_group - 1 then
                    vfy_par_done         <= '1';
                  else
                    vfy_sg               <= vfy_sg + 1;
                  end if;
                  vfy_ph                 <= "00";

              end case;



            when FETCH_SYNDROME_S =>
              fetch_in_progress          <= '1';

              -- If the current frame fetched is even MBU and it is not a single frame 
              -- in the subgroup, then fetch the next frame from the Syndromes Handler.
              if fetch_in_progress = '0' or 
                 (i_read_syndromes_mem_d = '1' and odd_eff = '0' and 
                   single_frame(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0))) = '0') then
                i_read_syndromes_mem     <= '1';
              end if;

              -- If the current frame is the single frame in the subgroup,
              -- the frame is stored to the ERROR CORRECTION FIFO
              -- (Rev. 1.17: unless its syndrome locates a bit - CHECK_PARITY_S first)
              if i_read_syndromes_mem_d = '1' and odd_eff = '0' and
                 single_frame(conv_integer(err_frame_address(log2(subgroups_per_group)-1 downto 0))) = '1' then
                i_err_corr_single_frame  <= '1';
              else
                i_err_corr_single_frame  <= '0';
              end if;

              -- In case that the current frame is even MBU and it is not a single frame
              -- the algorithm cannot correct this and asserts the uncorr_frames_in_subgr.
              if i_read_syndromes_mem_d = '1' and odd_eff = '0' and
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
              -- Rev. 1.17: a located syndrome the parity does not confirm, in a
              -- frame that is alone in its subgroup, is an odd error of three or
              -- more bits whose syndrome aliases to a position: the frame is
              -- reconstructed from the subgroup parity, as before (the subgroup
              -- has passed the syndrome-consistency check).
              if parity_fetched = '1' and calc_word_rd_data(conv_integer(i_err_corr_frame_synbit)) = '0' then
                if single_frame(conv_integer(i_err_corr_frame_address(log2(subgroups_per_group)-1 downto 0))) = '1' then
                  i_err_corr_single_frame <= '1';
                  parity_fallback         <= '1';
                else
                  frames_for_scan_write(conv_integer(i_err_corr_frame_address(log2(subgroups_per_group)-1 downto 0))) <= '1';
                  frames_for_scan_exist(conv_integer(i_err_corr_frame_address(log2(subgroups_per_group)-1 downto 0))) <= '1';
                end if;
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
              elsif i_err_corr_single_frame = '0' and err_corr_fifo_full = '0' then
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
