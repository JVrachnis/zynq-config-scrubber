---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
--
-- File         = icap_arbiter.vhd
--
-- Purpose      = ICAP Arbiter
--
-- Library      = work
--
-- Dependencies = icap_pkg, log2_pkg
--
-- Author       = V. Vlagkoulis
--
-- Copyright    = University of Piraeus 2020
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.conv_std_logic_vector;
use work.scrubber_ip_pkg.all;
use work.log2_pkg.all;


entity icap_arbiter is
   generic
     (
     number_of_channels      : integer := 3;
     bits_per_word           : integer := 32;
     frame_addr_width        : integer := 26;
     words_per_frame         : integer := 101;
     max_frames_per_group    : integer := 64
     );
   port
     (
     clk                     : in  std_logic;
     reset                   : in  std_logic;
     -- ICAP Controller Interface
     start                   : out std_logic;
     stop                    : out std_logic;
     write_command           : out std_logic;
     register_access         : out std_logic;
     desync                  : out std_logic;
     busy                    : in  std_logic;
     synced                  : in  std_logic;
     data_in_fetch           : in  std_logic;
     data_out_valid          : in  std_logic;
     frame_addr              : out std_logic_vector(frame_addr_width-1 downto 0);
     num_of_frames           : out std_logic_vector(19 downto 0);
     current_frame_index     : in  std_logic_vector(19 downto 0);
     current_word_index      : in  std_logic_vector(log2(words_per_frame)-1 downto 0);
     data_in                 : out std_logic_vector(bits_per_word-1 downto 0);
     data_out                : in  std_logic_vector(bits_per_word-1 downto 0);
     -- ICAP Arbiter Interface
     arb_request             : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_grant               : out std_logic_vector(number_of_channels-1 downto 0);
     -- 2026-09-03 observability: [1:0] state [3:2] selected_channel
     -- [6:4] arbiter_register [9:7] grant_register [10] icap_granted  (3-channel build)
     arb_dbg                 : out std_logic_vector(10 downto 0);
     arb_start               : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_stop                : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_write_command       : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_register_access     : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_desync              : in  std_logic_vector(number_of_channels-1 downto 0);
     arb_busy                : out std_logic_vector(number_of_channels-1 downto 0);
     arb_synced              : out std_logic_vector(number_of_channels-1 downto 0);
     arb_data_in_fetch       : out std_logic_vector(number_of_channels-1 downto 0);
     arb_data_out_valid      : out std_logic_vector(number_of_channels-1 downto 0);
     arb_frame_addr          : in  arb_frame_addr_t(number_of_channels-1 downto 0);
     arb_num_of_frames       : in  arb_num_of_frames_t(number_of_channels-1 downto 0);
     arb_current_frame_index : out arb_current_frame_index_t(number_of_channels-1 downto 0);
     arb_current_word_index  : out arb_current_word_index_t(number_of_channels-1 downto 0);
     arb_data_in             : in  arb_data_t(number_of_channels-1 downto 0);
     arb_data_out            : out arb_data_t(number_of_channels-1 downto 0)
     );
end icap_arbiter;

architecture rtl of icap_arbiter is


type state_t                 is (IDLE_S, ARBITRATE_S, GRANT_S, END_S);
signal current_state         : state_t;
attribute fsm_safe_state : string;
attribute fsm_safe_state of current_state : signal is "reset_state";  -- 2026 hardening
signal arbiter_register      : std_logic_vector(number_of_channels-1 downto 0);
signal selected_channel      : std_logic_vector(log2(number_of_channels)-1 downto 0);
signal grant_register        : std_logic_vector(number_of_channels-1 downto 0);
signal icap_granted          : std_logic;
signal toggle                : std_logic;
signal match_found           : std_logic;



begin

-------------------------------------------------------------------------------
-- Signal Assignments
-------------------------------------------------------------------------------
start                        <= arb_start(conv_integer(selected_channel));
stop                         <= arb_stop(conv_integer(selected_channel));
write_command                <= arb_write_command(conv_integer(selected_channel));
register_access              <= arb_register_access(conv_integer(selected_channel));
desync                       <= arb_desync(conv_integer(selected_channel));
frame_addr                   <= arb_frame_addr(conv_integer(selected_channel));
num_of_frames                <= arb_num_of_frames(conv_integer(selected_channel));
data_in                      <= arb_data_in(conv_integer(selected_channel));

arb_dbg(1 downto 0) <= "00" when current_state = IDLE_S else "01" when current_state = ARBITRATE_S
                       else "10" when current_state = GRANT_S else "11";
arb_dbg(3 downto 2) <= selected_channel(1 downto 0);
arb_dbg(6 downto 4) <= arbiter_register(2 downto 0);
arb_dbg(9 downto 7) <= grant_register(2 downto 0);
arb_dbg(10)         <= icap_granted;

arb_out_signals_g: for i in 0 to number_of_channels-1 generate
  arb_grant(i)               <= grant_register(i) and icap_granted;
  arb_busy(i)                <= busy;
  arb_synced(i)              <= synced;
  arb_data_in_fetch(i)       <= data_in_fetch;
  arb_data_out_valid(i)      <= data_out_valid;
  arb_current_frame_index(i) <= current_frame_index;
  arb_current_word_index(i)  <= current_word_index;
  arb_data_out(i)            <= data_out;
end generate arb_out_signals_g;



-------------------------------------------------------------------------------
-- Control Logic
-------------------------------------------------------------------------------
control_logic_p:
  process(clk)
    begin
      if clk'event and clk = '1' then

        if reset = '1' then
          current_state                <= IDLE_S;
          arbiter_register             <= conv_std_logic_vector(1, number_of_channels);
          selected_channel             <= (others => '0');
          grant_register               <= (others => '0');
          icap_granted                 <= '0';
          toggle                       <= '0';
          match_found                  <= '0';

        else



          case current_state is


            when IDLE_S =>
              icap_granted             <= '0';
              grant_register           <= (others => '0');
              toggle                   <= '0';
              match_found              <= '0';

              -- If a request exists, the state machine proceeds to the ARBITRATE_S state.
              if arb_request /= 0 then
                current_state          <= ARBITRATE_S;
              else
                current_state          <= IDLE_S;
              end if;



            when ARBITRATE_S =>
              icap_granted             <= '0';
              toggle                   <= not toggle;

              -- If a request match is found, thecc"match_found" signal is asserted.
              if toggle = '0' and (arb_request and arbiter_register) /= 0 then
                match_found            <= '1';
              else
                match_found            <= '0';
              end if;

              -- The arbiter register is rotated until a match is found.
              -- This register contains a bit that has a value of '1'
              -- which is rotated until it matches the first request.
              if toggle = '1' then
                arbiter_register(0)    <= arbiter_register(number_of_channels-1);
                for i in 1 to number_of_channels-1 loop
                  arbiter_register(i)  <= arbiter_register(i-1);
                end loop;
              end if;

              -- If a request exists the channel register
              -- increments until a match is found. This register is used to
              -- control the multiplexer that drives the Arbiter input signals.
              if toggle = '1' and match_found = '0' then
                if selected_channel = number_of_channels-1 then
                  selected_channel     <= (others => '0');
                else
                  selected_channel     <= selected_channel + 1;
                end if;
              end if;

              -- If a match is found, the state machine proceeds to the GRANT_S state.
              if match_found = '1' then
                current_state          <= GRANT_S;
              else
                current_state          <= ARBITRATE_S;
              end if;

              -- In addition upon finding the wining requestor, the
              -- grant_register is loaded. This register is used to drive the
              -- grant signal to the wining requestor
              if match_found = '1' then
                icap_granted           <= '1';
                for i in 0 to number_of_channels-1 loop
                  if selected_channel = i then
                    grant_register(i)  <= '1';
                  else
                    grant_register(i)  <= '0';
                  end if;
                end loop;
              end if;



            when GRANT_S =>
              -- If a arb_request of the wining requestor is deasserted then
              -- the state machine goes to IDLE_S. Otherwise, it remains to GRANT_S.
              if icap_granted = '1' and (arb_request and grant_register) = 0 then
                current_state          <= END_S;
              else
                current_state          <= GRANT_S;
              end if;



            when END_S =>
              icap_granted             <= '0';
              grant_register           <= (others => '0');
              current_state            <= IDLE_S;

              -- In this state, the state machine remanins one cycle and
              -- the channel register increments by 1 for the next arbitration.
              if selected_channel = number_of_channels-1 then
                selected_channel       <= (others => '0');
              else
                selected_channel       <= selected_channel + 1;
              end if;

            end case;

        end if;
      end if;
    end process control_logic_p;



end rtl;
