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
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use work.log2_pkg.all;

entity algorithm_icap_if is
   generic
     (
     total_frames            : integer := 5153;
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
     icap_num_of_frames      : out std_logic_vector(log2(total_frames)-1 downto 0);
     icap_current_frame_index: in  std_logic_vector(log2(max_frames_per_group)-1 downto 0);
     icap_current_word_index : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     icap_word_in            : out std_logic_vector(bits_per_word-1 downto 0);
     icap_word_out           : in  std_logic_vector(bits_per_word-1 downto 0);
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
     err_corr_frame_synbit   : in  std_logic_vector(log2(bits_per_word)-1 downto 0)
     );
end algorithm_icap_if;

architecture rtl of algorithm_icap_if is

type state_t                           is (IDLE_S, FETCH_FRAME_S, CORRECT_WITH_PARITY_S, CORRECT_SBU_S);
signal current_state                   : state_t;
signal next_state                      : state_t;
signal i_err_corr_fifo_read            : std_logic;
signal correct_using_parity            : std_logic;
signal err_frame_address               : std_logic_vector(frame_addr_width-1 downto 0);
signal err_word_position               : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal err_bit_position                : std_logic_vector(log2(bits_per_word)-1 downto 0);
signal correction_mask_word            : std_logic_vector(bits_per_word-1 downto 0);
signal frame_buffer_write              : std_logic;
signal frame_buffer_read               : std_logic;
signal frame_buffer_empty              : std_logic;
signal frame_buffer_wrdata             : std_logic_vector(bits_per_word-1 downto 0);
signal frame_buffer_rddata             : std_logic_vector(bits_per_word-1 downto 0);
signal i_calc_word_rd_addr             : std_logic_vector(log2(words_per_frame)-1 downto 0);
signal icap_busy_d                     : std_logic;
signal icap_word_in_d                  : std_logic_vector(bits_per_word-1 downto 0);

begin

-------------------------------------------------------------------------------
-- Signal Assignments
-------------------------------------------------------------------------------
err_corr_busy                          <= '0' when (current_state = IDLE_S) else '1';
err_corr_fifo_read                     <= i_err_corr_fifo_read;
icap_frame_addr                        <= err_frame_address;
icap_stop                              <= '0';
icap_register_access                   <= '0';
icap_num_of_frames                     <= conv_std_logic_vector(1, log2(total_frames));
frame_buffer_read                      <= icap_data_in_fetch;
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
  process(current_state, err_corr_fifo_empty, icap_grant, icap_busy, icap_busy_d, correct_using_parity)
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
          if icap_grant = '1' and icap_busy = '0' and icap_busy_d = '1' and correct_using_parity = '1' then
            next_state       <= CORRECT_WITH_PARITY_S;
          elsif icap_grant = '1' and icap_busy = '0' and icap_busy_d = '1' then
            next_state       <= CORRECT_SBU_S;
          else
            next_state       <= FETCH_FRAME_S;
          end if;


        when CORRECT_WITH_PARITY_S =>
          if icap_busy = '0' and icap_busy_d = '1' then
            next_state       <= IDLE_S;
          else
            next_state       <= CORRECT_WITH_PARITY_S;
          end if;


        when CORRECT_SBU_S =>
          if icap_busy = '0' and icap_busy_d = '1' then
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
          icap_request                 <= '0';
          icap_start                   <= '0';
          icap_write_command           <= '0';
          icap_desync                  <= '0';
          icap_word_in                 <= (others => '0');
          frame_buffer_write           <= '0';
          frame_buffer_wrdata          <= (others => '0');
          correction_mask_word         <= (others => '0');
        else
          i_err_corr_fifo_read         <= '0';
          calc_word_read               <= '0';
          icap_start                   <= '0';


          case current_state is

            when IDLE_S =>
              i_calc_word_rd_addr      <= (others => '0');

              if err_corr_fifo_empty = '0' then
                i_err_corr_fifo_read   <= '1';
                icap_request           <= '1';
              else
                icap_request           <= '0';
              end if;



            when FETCH_FRAME_S =>
              icap_write_command       <= '0';
              icap_desync              <= '0';

              if i_err_corr_fifo_read = '1' then
                correct_using_parity   <= err_corr_single_frame;
                err_frame_address      <= err_corr_group_addr(frame_addr_width-1 downto log2(max_frames_per_group)) &
                                          err_corr_frame_address;
                err_word_position      <= err_corr_frame_synword;
                err_bit_position       <= err_corr_frame_synbit;
                calc_subgroup_rd_addr  <= err_corr_frame_address(log2(subgroups_per_group)-1 downto 0);
                icap_request           <= '1';
              end if;

              if icap_grant = '1' and icap_busy = '0' and icap_busy_d = '1' then
                icap_start             <= '0';
              elsif icap_grant = '1' then
                icap_start             <= '1';
              end if;

              if icap_grant = '1' then
                frame_buffer_write     <= icap_data_out_valid;
                frame_buffer_wrdata    <= icap_word_out;
              end if;

              for i in 0 to bits_per_word-1 loop
                if i = err_bit_position then
                  correction_mask_word(i) <= '1';
                else
                  correction_mask_word(i) <= '1';
                end if;
              end loop;




            when CORRECT_WITH_PARITY_S =>
              icap_write_command       <= '1';
              calc_word_read           <= '1';

              if icap_busy = '0' and icap_busy_d = '1' then
                icap_start             <= '0';
              elsif calc_read_grant = '1' then
                icap_start             <= '1';
              end if;

              if frame_buffer_empty = '1' then
                calc_read_request      <= '0';
              else
                calc_read_request      <= '1';
              end if;

              if icap_data_in_fetch = '1' then
                icap_word_in           <= frame_buffer_rddata xor calc_word_rd_data;
              end if;

              if icap_data_in_fetch = '1' then
                i_calc_word_rd_addr    <= i_calc_word_rd_addr + 1; ------ MUST BE SYNCHRONIZED ----- ONE CYCLE EARLIER
              end if;



            when CORRECT_SBU_S =>
              icap_write_command       <= '1';

              if icap_busy = '0' and icap_busy_d = '1' then
                icap_start             <= '0';
              else
                icap_start             <= '1';
              end if;

              if icap_data_in_fetch = '1' and err_word_position = icap_current_word_index then
                icap_word_in_d           <= frame_buffer_rddata xor correction_mask_word;
              elsif icap_data_in_fetch = '1' then
                icap_word_in_d           <= frame_buffer_rddata;
              end if;
                icap_word_in<=icap_word_in_d;

            end case;

        end if;
      end if;
    end process control_logic_p;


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
    progempty_threshold      => 1
    )
  port map
    (
    clk                      => clk,
    areset_n                 => '1',
    sreset                   => reset,
    write_mem                => frame_buffer_write,
    read_mem                 => frame_buffer_read,
    data_in                  => frame_buffer_wrdata,
    data_out                 => frame_buffer_rddata,
    data_count               => open,
    empty                    => frame_buffer_empty,
    full                     => open,
    progempty                => open,
    progfull                 => open,
    progfull2                => open
    );


end rtl;
