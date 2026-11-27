---------------------------------- VHDL Code ----------------------------------
-- package      = N/A
--
-- File         = scrubber_ip.vhd
--
-- Purpose      = Scrubber IP Core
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
use work.scrubber_ip_pkg.all;
use work.log2_pkg.all;
Library UNISIM;
use UNISIM.vcomponents.all;


entity scrubber_ip_wrapper is
   port
     (
     clk                          : in  std_logic;
     reset                        : in  std_logic;
     -- Control Interface
     enable                       : in  std_logic;
     golden_pmem_init             : in  std_logic;
     -- Status Interface
     status_state                 : out std_logic_vector(2 downto 0);
     heartbeat                    : out std_logic
     );
end scrubber_ip_wrapper;

architecture wrapper of scrubber_ip_wrapper is

     -- ICAP primitive Interface
signal icap_csn                     : std_logic;
signal icap_rd_wrn                  : std_logic;
signal icap_wrdata                  : std_logic_vector(bits_per_word_c-1 downto 0);
signal icap_rddata                  : std_logic_vector(bits_per_word_c-1 downto 0);
signal icap_ready                   : std_logic;
signal icap_clk                     : std_logic;
     -- FRAME ECC primitive Interface
signal fecc_syndromevalid           : std_logic;
signal fecc_eccerror                : std_logic;
signal fecc_syndrome                : std_logic_vector(log2(words_per_frame_c)+log2(bits_per_word_c) downto 0);
signal fecc_crcerror                : std_logic;
signal fecc_far                     : std_logic_vector(frame_addr_width_c-1 downto 0);
signal fecc_synword                 : std_logic_vector(log2(words_per_frame_c)-1 downto 0);
signal fecc_synbit                  : std_logic_vector(log2(bits_per_word_c)-1 downto 0);
signal fecc_eccerrorsingle          : std_logic;




begin


-- FRAME_ECCE2: Configuration Frame Error Correction
-- 7 Series
-- Xilinx HDL Libraries Guide, version 13.1
FRAME_ECCE2_inst : FRAME_ECCE2
generic map (
FARSRC => "FAR", -- Determines if the output of FAR[25:0] configuration register points
-- to the FAR or EFAR. Sets configuration option register bit CTL0[7].
FRAME_RBT_IN_FILENAME => "NONE" -- This file is output by the ICAP_E2 model and it contains Frame Data
-- information for the Raw Bitstream (RBT) file. The FRAME_ECCE2 model
-- will parse this file, calculate ECC and output any error conditions.
)
port map (
CRCERROR => fecc_crcerror, -- 1-bit output: Output indicating a CRC error.
ECCERROR => fecc_eccerror, -- 1-bit output: Output indicating an ECC error.
ECCERRORSINGLE => fecc_eccerrorsingle, -- 1-bit output: Output Indicating single-bit Frame ECC error detected.
FAR => fecc_far, -- 26-bit output: Frame Address Register Value output.
SYNBIT => fecc_synbit, -- 5-bit output: Output bit address of error.
SYNDROME => fecc_syndrome, -- 13-bit output: Output location of erroneous bit.
SYNDROMEVALID => fecc_syndromevalid, -- 1-bit output: Frame ECC output indicating the SYNDROME output is
-- valid.
SYNWORD => fecc_synword -- 7-bit output: Word output in the frame where an ECC error has been
-- detected.
);
-- End of FRAME_ECCE2_inst instantiation



-- ICAPE2: Internal Configuration Access Port
-- 7 Series
-- Xilinx HDL Libraries Guide, version 13.1
ICAPE2_inst : ICAPE2
generic map (
DEVICE_ID => x"13722093", -- Specifies the pre-programmed Device ID value
ICAP_WIDTH => "X32", -- Specifies the input and output data width to be used with the ICAPE2.
-- Possible values: (X18,X16 or X32).
SIM_CFG_FILE_NAME => "NONE" -- Specifies the Raw Bitstream (RBT) file to be parsed by the simulation
-- model
)
port map (
O => icap_rddata, -- 32-bit output: Configuration data output bus
CLK => icap_clk, -- 1-bit input: Clock Input
CSIB => icap_csn, -- 1-bit input: Active-Low ICAP Enable
I => icap_wrdata, -- 32-bit input: Configuration data input bus
RDWRB => icap_rd_wrn -- 1-bit input: Read/Write Select input
);
-- End of ICAPE2_inst instantiation



scrubber: entity work.scrubber_ip
  port map
    (
    clk                           => clk,
    clk_free                      => clk,   -- 2026-09: no test freeze in the standalone top
    sim_wd_near                   => '0',   -- Rev. 1.17: simulation-only watchdog shortcut, tied off in hardware
    reset                         => reset,
    -- Control Interface
    enable                        => enable,
    golden_pmem_init              => golden_pmem_init,
    start_frame_addr              => "00" & x"000000",
    end_frame_addr                => "10" & x"000000",
    -- Status Interface
    status_state                  => status_state,
    heartbeat                     => heartbeat,
    -- ICAP primitive Interface
    icap_csn                      => icap_csn,
    icap_rd_wrn                   => icap_rd_wrn,
    icap_wrdata                   => icap_wrdata,
    icap_rddata                   => icap_rddata,
    icap_ready                    => '1',
    icap_clk                      => icap_clk,
    -- FRAME ECC primitive Interface
    fecc_syndromevalid            => fecc_syndromevalid,
    fecc_eccerror                 => fecc_eccerror,
    fecc_syndrome                 => fecc_syndrome,
    fecc_crcerror                 => fecc_crcerror,
    fecc_far                      => fecc_far,
    fecc_synword                  => fecc_synword,
    fecc_synbit                   => fecc_synbit,
    fecc_eccerrorsingle           => fecc_eccerrorsingle,
    -- Fault Injection Interface
    inject_request                => '0',
    inject_start                  => '0',
    inject_stop                   => '0',
    inject_write_command          => '0',
    inject_register_access        => '0',
    inject_desync                 => '0',
    inject_frame_addr             => (others => '0'),
    inject_num_of_frames          => (others => '0'),
    inject_data_in                => (others => '0')
    );



end wrapper;
