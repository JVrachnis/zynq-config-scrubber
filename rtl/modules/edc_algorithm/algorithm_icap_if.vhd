---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
--
-- File         = algorithm_icap_if.vhd
--
-- Purpose      = Algorithm ICAP I/F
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
use ieee.numeric_std.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use work.log2_pkg.all;

entity algorithm_icap_if is
   generic
     (
     words_per_frame         : integer := 101;
     bits_per_word           : integer := 32;
     frame_addr_width        : integer := 26;
     subgroups_per_group     : integer := 2;
     max_frames_per_group    : integer := 64
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     -- ICAP Controller Interface
     icap_request            : out std_logic;
     icap_grant              : in  std_logic;
     icap_start              : out std_logic;
     icap_stop               : out std_logic;
     icap_write_command      : out std_logic;
     icap_register_access    : out std_logic;
     icap_desync             : out std_logic;
     icap_busy               : in  std_logic;
     icap_synced             : in  std_logic;
     icap_data_in_fetch      : in  std_logic;
     icap_data_out_valid     : in  std_logic;
     icap_frame_addr         : out std_logic_vector(frame_addr_width-1 downto 0);
     icap_num_of_frames      : out std_logic_vector(19 downto 0);
     icap_current_frame_index: in  std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     icap_current_word_index : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     icap_data_in            : out std_logic_vector(bits_per_word-1 downto 0);
     icap_data_out           : in  std_logic_vector(bits_per_word-1 downto 0);
     -- Calculated Parity Memory
     calc_word_read          : out std_logic;
     calc_word_rd_addr       : out std_logic_vector(log2(words_per_frame)-1 downto 0);
     calc_subgroup_rd_addr   : out std_logic_vector(log2(subgroups_per_group)-1 downto 0);
     calc_word_rd_data       : in  std_logic_vector(bits_per_word - 1 downto 0);
     calc_read_request       : out std_logic;
     calc_read_grant         : in  std_logic;
     -- Algorithm ICAP Interface
     err_corr_busy           : out std_logic;
     err_corr_group_addr     : in  std_logic_vector(frame_addr_width-1 downto 0);
     -- Error Correction FIFO
     err_corr_fifo_empty     : in  std_logic;
     err_corr_fifo_read      : out std_logic;
     err_corr_single_frame   : in  std_logic;
     err_corr_frame_address  : in  std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     err_corr_frame_synword  : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     err_corr_frame_synbit   : in  std_logic_vector(log2(bits_per_word)-1 downto 0);
     -- Rev. 1.17 (D4), observation only: a fetched frame was dropped because
     -- the frame buffer did not hold exactly one frame
     fbuf_abort              : out std_logic
     );
end algorithm_icap_if;

architecture rtl of algorithm_icap_if is

type state_t                           is (IDLE_S, FETCH_FRAME_S, MERGE_S, CORRECT_WITH_PARITY_S, CORRECT_SBU_S,
                                           CHECK_BUF_S);  -- Rev. 1.17, appended
signal current_state                   : state_t:=IDLE_S;
-- 2026 hardening: recover from SEU-induced illegal FSM states (Vivado synthesis attr).
attribute fsm_safe_state : string;
attribute fsm_safe_state of current_state : signal is "reset_state";
signal next_state                      : state_t:=IDLE_S;
signal i_err_corr_fifo_read            : std_logic;
signal correct_using_parity            : std_logic;
signal err_frame_address               : std_logic_vector(frame_addr_width-1 downto 0);
signal err_word_position               : std_logic_vector(log2(words_per_frame)-1 downto 0);
-- 2026 fix: local count of words streamed to the controller during the SBU
-- write-back. The old flip condition compared against the CONTROLLER's
-- icap_current_word_index (err_word_position+1 = index), a cross-module
-- fetch-ahead phase assumption that held only by placement luck: ILA
-- 2026-09-01 caught the stream leading the index by 2, the equality never
-- firing, and the frame being rewritten verbatim - the uncorrectable-loop
-- silicon signature. Counting our own loads is phase-independent.
signal stream_word_cnt                 : std_logic_vector(7 downto 0) := (others => '0');
-- 2026 fix (parity path): the old CORRECT_WITH_PARITY_S XORed the outgoing
-- stream with calc_word_rd_data addressed by a counter racing the controller's
-- fetch pipeline (the legacy "MUST BE SYNCHRONIZED" comment). MERGE_S instead
-- rotates the frame buffer once between the read and write ops, folding the
-- calc parity in at a self-paced 4-cycle-per-word rhythm - the calc read
-- latency is a fixed RTL pipeline (1 cycle), identical in sim and silicon.
signal merge_idx                       : std_logic_vector(log2(words_per_frame)-1 downto 0) := (others => '0');
signal merge_ph                        : std_logic_vector(1 downto 0) := (others => '0');
signal merge_word                      : std_logic_vector(bits_per_word-1 downto 0) := (others => '0');
signal merge_done                      : std_logic := '0';
signal err_bit_position                : std_logic_vector(log2(bits_per_word)-1 downto 0);
signal correction_mask_word            : std_logic_vector(bits_per_word-1 downto 0);
signal frame_buffer_write              : std_logic;
signal frame_buffer_read               : std_logic;
signal frame_buffer_empty              : std_logic;
signal frame_buffer_wrdata             : std_logic_vector(bits_per_word-1 downto 0);
signal frame_buffer_rddata             : std_logic_vector(bits_per_word-1 downto 0);
signal frame_buffer_progempty          : std_logic;
signal frame_buffer_data_count         : std_logic_vector(log2(words_per_frame) downto 0 );
signal i_calc_word_rd_addr             : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal icap_busy_d                     : std_logic;
signal idle_wait                       : unsigned(12 downto 0) := (others => '0');
signal icap_request_i                  : std_logic := '0';   -- readable shadow of the out port
signal icap_data_in_d                  : std_logic_vector(bits_per_word-1 downto 0);
signal icap_data_out_valid_d           : std_logic;
signal icap_data_in_fetch_d            : std_logic;
-- Rev. 1.17 (D4): the frame buffer was reset by `reset` only. Anything that
-- left words in it (a gated core clock in test builds, an aborted fetch)
-- shifted every later correction by the residue, one word less per episode:
-- ~60 garbage frame writes (audit V9/V10). It is now flushed whenever the
-- interface is idle, and a write is started only if the fetch left exactly
-- words_per_frame words in it (CHECK_BUF_S); otherwise the frame is dropped
-- unwritten and re-detected by the scan.
signal fb_flush                        : std_logic := '0';
signal fb_sreset                       : std_logic;
attribute mark_debug                                                                                                                                                                                                                 : string;
  attribute mark_debug of merge_idx,merge_ph,merge_word,merge_done,calc_subgroup_rd_addr,frame_buffer_wrdata,frame_buffer_write,frame_buffer_read,correct_using_parity,i_calc_word_rd_addr,calc_word_rd_data,frame_buffer_rddata,stream_word_cnt,icap_data_in_fetch,icap_data_in_fetch_d,calc_word_read,calc_read_grant,icap_grant,reset,err_corr_fifo_empty,err_corr_busy,err_corr_single_frame,err_corr_frame_address,err_corr_frame_synword,err_corr_frame_synbit,i_err_corr_fifo_read: signal is "true";
begin
icap_request <= icap_request_i;
fb_sreset    <= reset or fb_flush;

-------------------------------------------------------------------------------
-- Signal Assignments
-------------------------------------------------------------------------------
err_corr_fifo_read                     <= i_err_corr_fifo_read;
icap_frame_addr                        <= err_frame_address;
icap_stop                              <= '0';
icap_register_access                   <= '0';
icap_num_of_frames                     <= conv_std_logic_vector(1, 20);

calc_word_rd_addr                      <= i_calc_word_rd_addr;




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
  -- 2026 sim fix: icap_data_in_fetch(_d) and icap_synced were missing from the
  -- sensitivity list. Synthesis ignores sensitivity lists, so hardware behaves
  -- correctly, but behavioral simulation never re-evaluated the process on the
  -- one-cycle data_in_fetch falling edge and the FSM hung in the CORRECT states.
  process(current_state, err_corr_fifo_empty, icap_grant, icap_busy, icap_busy_d, correct_using_parity,icap_data_out_valid,icap_data_out_valid_d,icap_data_in_fetch,icap_data_in_fetch_d,icap_synced,merge_done,frame_buffer_data_count)
    begin

      case current_state is

        when IDLE_S =>
          -- If the Error Correction FIFO has at least one frame to be corrected,
          -- it proceeds to the FETCH_FRAME_S state
          if err_corr_fifo_empty = '0' then
            next_state       <= FETCH_FRAME_S;
          else
            next_state       <= IDLE_S;
          end if;


        when FETCH_FRAME_S =>
          -- Rev. 1.17: both corrections go through CHECK_BUF_S
          if icap_grant = '1' and icap_data_out_valid = '0' and icap_data_out_valid_d = '1' and icap_synced='1' then
            next_state       <= CHECK_BUF_S;
          else
            next_state       <= FETCH_FRAME_S;
          end if;


        when CHECK_BUF_S =>
          -- Rev. 1.17 (D4): the last word of the fetch was pushed on the edge
          -- that entered this state, so the count is final here
          if frame_buffer_data_count /= words_per_frame then
            next_state       <= IDLE_S;
          elsif correct_using_parity = '1' then
            next_state       <= MERGE_S;
          else
            next_state       <= CORRECT_SBU_S;
          end if;


        when MERGE_S =>
          if merge_done = '1' then
            next_state       <= CORRECT_WITH_PARITY_S;
          else
            next_state       <= MERGE_S;
          end if;

        when CORRECT_WITH_PARITY_S =>
          if icap_data_in_fetch_d = '1' and icap_data_in_fetch = '0' then
              next_state       <= IDLE_S;
          else
            next_state       <= CORRECT_WITH_PARITY_S;
          end if;


        when CORRECT_SBU_S =>
          if icap_data_in_fetch_d = '1' and icap_data_in_fetch = '0' then
              next_state       <= IDLE_S;
          else
            next_state       <= CORRECT_SBU_S;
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
          i_err_corr_fifo_read         <= '0';
          correct_using_parity         <= '0';
          calc_read_request            <= '0';
          calc_word_read               <= '0';
          calc_subgroup_rd_addr        <= (others => '0');
          i_calc_word_rd_addr          <= (others => '0');
          err_frame_address            <= (others => '0');
          err_word_position            <= (others => '0');
          err_bit_position             <= (others => '0');
          icap_request_i <= '0';
          icap_start                   <= '0';
          icap_write_command           <= '0';
          icap_desync                  <= '0';
          icap_data_in                 <= (others => '0');
          frame_buffer_write           <= '0';
          frame_buffer_wrdata          <= (others => '0');
          correction_mask_word         <= (others => '0');
          icap_busy_d                  <= '0';
          icap_data_out_valid_d        <= '0';
          err_corr_busy <='0';
          fb_flush                     <= '0';
          fbuf_abort                   <= '0';
        else
          fb_flush                     <= '0';
          fbuf_abort                   <= '0';
          i_err_corr_fifo_read         <= '0';
          calc_word_read               <= '0';
          icap_start                   <= '0';
          frame_buffer_read            <= '0';
          icap_busy_d<=icap_busy;
          icap_data_in_fetch_d<=icap_data_in_fetch;
          icap_data_out_valid_d<=icap_data_out_valid;
          
          case current_state is

            when IDLE_S =>
              i_calc_word_rd_addr      <= (others => '0');
              -- Rev. 1.17 (D4): no residue may survive into the next fetch
              fb_flush                 <= '1';
              frame_buffer_write       <= '0';

              if err_corr_fifo_empty = '0' then
                i_err_corr_fifo_read   <= '1';
                icap_request_i <= '1';
                err_corr_busy <='1';
              else
                err_corr_busy <='0';
                icap_desync <= '1';
              end if;

              if icap_synced='0' and icap_busy='0' then
                icap_request_i <= '0';
                idle_wait              <= (others => '0');
              elsif icap_request_i = '1' and err_corr_fifo_empty = '1' then
                -- 2026-09-03: the controller honours a desync only while its
                -- operation_done/stopped flag is set, and that flag is cleared
                -- by any re-sync. If the last transaction was followed by one,
                -- this desync is never honoured and the request - and the
                -- grant, and the whole configuration port - was held forever
                -- (silicon: alg=1/1 with the algorithm idle, scan dead,
                -- watchdog held off). Give up after 4096 cycles; the next
                -- episode re-syncs on entry anyway.
                if idle_wait(12) = '1' then
                  icap_request_i <= '0';
                  icap_desync          <= '0';
                  idle_wait            <= (others => '0');
                else
                  idle_wait            <= idle_wait + 1;
                end if;
              else
                idle_wait              <= (others => '0');
              end if;
            when FETCH_FRAME_S =>

              icap_write_command       <= '0';
              icap_desync              <= '0';

              if i_err_corr_fifo_read = '1' then
                icap_request_i <= '1';
                correct_using_parity   <= err_corr_single_frame;
                err_frame_address      <= err_corr_group_addr(frame_addr_width-1 downto log2(max_frames_per_group)) &
                                          err_corr_frame_address;
                err_word_position      <= err_corr_frame_synword;
                err_bit_position       <= err_corr_frame_synbit;
                calc_subgroup_rd_addr  <= err_corr_frame_address(log2(subgroups_per_group)-1 downto 0);

              end if;


              -- 2026 fix: level start while granted (pcalc pattern); the old
              -- busy-edge pulse deadlocked when the controller parked busy/synced.
              icap_start             <= icap_grant;

              if icap_grant = '1' then
                frame_buffer_write     <= icap_data_out_valid;
                frame_buffer_wrdata    <= icap_data_out;
              end if;
              stream_word_cnt        <= (others => '0');
              merge_idx              <= (others => '0');
              merge_ph               <= (others => '0');
              merge_done             <= '0';
              correction_mask_word<= (others => '0');      
              for i in 0 to bits_per_word-1 loop
                if i = err_bit_position then
                  correction_mask_word(i) <= '1';
                else
                  correction_mask_word(i) <= '0';
                end if;
              end loop;




            when CHECK_BUF_S =>
              -- Rev. 1.17 (D4): one cycle, no ICAP operation started
              frame_buffer_write       <= '0';
              if frame_buffer_data_count /= words_per_frame then
                fbuf_abort             <= '1';
                -- synthesis translate_off
                report "IFDBG frame buffer holds " & integer'image(conv_integer(frame_buffer_data_count))
                     & " words after the fetch - frame dropped, no write";
                -- synthesis translate_on
              end if;

            when MERGE_S =>
              -- 2026 fix: fold calc parity into the frame buffer by rotating
              -- it once (pop word j, XOR calc[j], push back). See the
              -- merge_idx declaration note. ICAP op not started yet.
              icap_start               <= '0';
              icap_write_command       <= '1';
              calc_word_read           <= '1';
              calc_read_request        <= '1';
              frame_buffer_read        <= '0';
              frame_buffer_write       <= '0';
              if calc_read_grant = '1' and merge_done = '0' then
                case merge_ph is
                  when "00" =>
                    -- present calc addr j (data valid 2 cycles later: addr
                    -- register + sync BRAM read); pop word j and capture it
                    i_calc_word_rd_addr <= merge_idx;
                    frame_buffer_read   <= '1';
                    merge_word          <= frame_buffer_rddata;
                    merge_ph            <= "01";
                  when "01" =>
                    merge_ph            <= "10";
                  when "10" =>
                    -- calc[j] on calc_word_rd_data now: push merged word
                    frame_buffer_write  <= '1';
                    frame_buffer_wrdata <= merge_word xor calc_word_rd_data;
                    merge_ph            <= "11";
                  when others =>
                    if merge_idx = conv_std_logic_vector(words_per_frame-1, merge_idx'length) then
                      merge_done        <= '1';
                    else
                      merge_idx         <= merge_idx + 1;
                    end if;
                    merge_ph            <= "00";
                end case;
              end if;

            when CORRECT_WITH_PARITY_S =>
              icap_write_command       <= '1';
              calc_word_read           <= '0';
              calc_read_request        <= '0';

              -- 2026 fix: level start while granted; the buffer already holds
              -- the merged (corrected) frame - stream it verbatim.
              icap_start             <= icap_grant;

              if frame_buffer_progempty /= '1' then
                frame_buffer_read        <= icap_data_in_fetch;
              end if;
              if icap_data_in_fetch_d = '1' then
                icap_data_in           <= frame_buffer_rddata;
              end if;



            when CORRECT_SBU_S =>
              
              icap_write_command       <= '1';

              -- 2026 fix: level start while granted (see FETCH_FRAME_S)
              icap_start             <= icap_grant;
              if frame_buffer_progempty /= '1' then
                frame_buffer_read        <= icap_data_in_fetch;
              end if;
              -- 2026 fix: flip keyed on the LOCAL stream position (see the
              -- stream_word_cnt declaration note), not the controller index.
              if icap_data_in_fetch_d = '1' then
                if stream_word_cnt = ("0" & err_word_position) then
                  icap_data_in         <= frame_buffer_rddata xor correction_mask_word;
                else
                  icap_data_in         <= frame_buffer_rddata;
                end if;
                if stream_word_cnt /= x"FF" then
                  stream_word_cnt      <= stream_word_cnt + 1;
                end if;
              end if;
            end case;

        end if;
      end if;
    end process control_logic_p;


-- synthesis translate_off
if_dbg: process(clk)
  variable last : state_t := IDLE_S;
  variable lb, lg, ls : std_logic := 'U';
begin
  if rising_edge(clk) then
    if current_state /= last then
      report "IFDBG state -> " & state_t'image(current_state);
      last := current_state;
    end if;
    if (icap_busy /= lb or icap_grant /= lg or icap_synced /= ls) and current_state = FETCH_FRAME_S then
      report "IFDBG fetch: grant=" & std_logic'image(icap_grant) & " busy=" & std_logic'image(icap_busy)
           & " synced=" & std_logic'image(icap_synced);
      lb := icap_busy; lg := icap_grant; ls := icap_synced;
    end if;
  end if;
end process;
-- synthesis translate_on

-------------------------------------------------------------------------------
-- This FIFO retains the data of the current frame to be corrected.
-------------------------------------------------------------------------------
frame_buffer: entity work.fwft_fifo
  generic map
    (
    async_reset              => false,
    sync_reset               => true,
    width                    => bits_per_word,
    depth                    => words_per_frame,
    progfull_threshold       => words_per_frame-1,
    progfull_threshold2      => words_per_frame-1,
    progempty_threshold      => 2
    )
  port map
    (
    clk                      => clk,
    areset_n                 => '1',
    sreset                   => fb_sreset,   -- Rev. 1.17: also flushed in IDLE_S
    write_mem                => frame_buffer_write,
    read_mem                 => frame_buffer_read,
    data_in                  => frame_buffer_wrdata,
    data_out                 => frame_buffer_rddata,
    data_count               => frame_buffer_data_count,
    empty                    => frame_buffer_empty,
    full                     => open,
    progempty                => frame_buffer_progempty,
    progfull                 => open,
    progfull2                => open
    );


end rtl;
