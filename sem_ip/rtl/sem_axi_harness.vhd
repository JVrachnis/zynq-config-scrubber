-- sem_axi_harness.vhd - AXI4-Lite control/observation harness for the SEM 4.1 controller
-- (thesis-extras/sem-ip, 2026-11-26; NOT YET SIMULATED OR BUILT). One clock domain: clk = icap_clk = AXI clock.
-- Register map: PLAN.md §2. Reads of 0x2C pop one byte of SEM's monitor report stream.
-- Monitor interface assumed first-word-fall-through on both FIFOs (as the example design's sem_mon_fifo).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sem_axi_harness is
  generic ( MON_AW : natural := 12 );          -- monitor FIFO depth 2**MON_AW bytes (4 KiB, 1 RAMB36)
  port (
    clk, aresetn : in std_logic;
    s_awaddr : in std_logic_vector(5 downto 0); s_awvalid : in std_logic; s_awready : out std_logic;
    s_wdata  : in std_logic_vector(31 downto 0); s_wstrb : in std_logic_vector(3 downto 0);
    s_wvalid : in std_logic; s_wready : out std_logic;
    s_bresp  : out std_logic_vector(1 downto 0); s_bvalid : out std_logic; s_bready : in std_logic;
    s_araddr : in std_logic_vector(5 downto 0); s_arvalid : in std_logic; s_arready : out std_logic;
    s_rdata  : out std_logic_vector(31 downto 0); s_rresp : out std_logic_vector(1 downto 0);
    s_rvalid : out std_logic; s_rready : in std_logic;
    -- SEM controller side
    status_heartbeat, status_initialization, status_observation, status_correction,
    status_classification, status_injection, status_essential, status_uncorrectable : in std_logic;
    monitor_txdata  : in  std_logic_vector(7 downto 0);
    monitor_txwrite : in  std_logic;
    monitor_txfull  : out std_logic;
    monitor_rxdata  : out std_logic_vector(7 downto 0);
    monitor_rxread  : in  std_logic;
    monitor_rxempty : out std_logic;
    inject_strobe   : out std_logic;
    inject_address  : out std_logic_vector(39 downto 0)
  );
end entity;

architecture rtl of sem_axi_harness is
  signal st, st_d : std_logic_vector(7 downto 0) := (others => '0');
  signal cyc : unsigned(31 downto 0) := (others => '0');
  signal inj_lo : std_logic_vector(31 downto 0) := (others => '0');
  signal inj_hi : std_logic_vector(7 downto 0) := (others => '0');
  signal strobe : std_logic := '0';
  signal t_cmd, t_obs, t_corr_r, t_corr_f, t_unc : unsigned(31 downto 0) := (others => '0');
  signal got_cr, got_cf, got_un : std_logic := '0';
  signal n_corr, n_unc, n_inj, n_hb : unsigned(15 downto 0) := (others => '0');
  signal txfull_seen, ovf_seen : std_logic := '0';
  -- monitor report FIFO (SEM -> host)
  type ram_t is array (0 to 2**MON_AW - 1) of std_logic_vector(7 downto 0);
  signal ram : ram_t;
  signal wp, rp : unsigned(MON_AW downto 0) := (others => '0');
  signal mf_empty, txfull_i : std_logic;
  -- command FIFO (host -> SEM), 16 bytes
  type cram_t is array (0 to 15) of std_logic_vector(7 downto 0);
  signal cram : cram_t := (others => (others => '0'));
  signal cwp, crp : unsigned(4 downto 0) := (others => '0');
  signal cf_full, cf_empty : std_logic;
  -- AXI
  signal aw_ok, w_ok, bvalid_i, rvalid_i : std_logic := '0';
  signal awaddr_q : std_logic_vector(5 downto 0) := (others => '0');
  signal wdata_q : std_logic_vector(31 downto 0) := (others => '0');
  signal rdata_i : std_logic_vector(31 downto 0) := (others => '0');
  signal head : std_logic_vector(7 downto 0) := (others => '0');
  signal wp_d1, wp_d2 : unsigned(MON_AW downto 0) := (others => '0');
  signal mf_avail : std_logic;
  -- no LUTRAM/SRL anywhere in the harness: LUTRAM content lives in configuration frames
  attribute ram_style : string;
  attribute ram_style of ram  : signal is "block";
  attribute ram_style of cram : signal is "registers";
begin
  st <= status_uncorrectable & status_essential & status_injection & status_classification &
        status_correction & status_observation & status_initialization & status_heartbeat;

  mf_empty <= '1' when wp = rp else '0';
  mf_avail <= '1' when wp_d2 /= rp else '0';
  -- 8 bytes of slack: SEM sees "full" before the RAM can overflow
  txfull_i <= '1' when (wp - rp) >= to_unsigned(2**MON_AW - 8, MON_AW+1) else '0';
  monitor_txfull <= txfull_i;
  cf_full  <= '1' when (cwp(4) /= crp(4)) and (cwp(3 downto 0) = crp(3 downto 0)) else '0';
  cf_empty <= '1' when cwp = crp else '0';
  monitor_rxempty <= cf_empty;
  monitor_rxdata  <= cram(to_integer(crp(3 downto 0)));
  inject_strobe  <= strobe;
  inject_address <= inj_hi & inj_lo;
  s_awready <= not aw_ok and not bvalid_i;
  s_wready  <= not w_ok and not bvalid_i;
  s_bvalid  <= bvalid_i; s_bresp <= "00";
  s_arready <= not rvalid_i;
  s_rvalid  <= rvalid_i; s_rresp <= "00"; s_rdata <= rdata_i;

  -- monitor FIFO write port (separate process: inferred simple dual-port RAM)
  p_mon_w : process (clk) begin
    if rising_edge(clk) then
      if monitor_txwrite = '1' and (wp - rp) < to_unsigned(2**MON_AW, MON_AW+1) then
        ram(to_integer(wp(MON_AW-1 downto 0))) <= monitor_txdata;
      end if;
      head <= ram(to_integer(rp(MON_AW-1 downto 0)));   -- synchronous read -> RAMB36
      wp_d1 <= wp; wp_d2 <= wp_d1;                       -- a byte is poppable 2 cycles after its write
    end if;
  end process;

  p_main : process (clk)
    variable a : integer range 0 to 15;
  begin
    if rising_edge(clk) then
      cyc  <= cyc + 1;
      st_d <= st;
      strobe <= '0';
      -- monitor FIFO bookkeeping (write side)
      if monitor_txwrite = '1' then
        if (wp - rp) < to_unsigned(2**MON_AW, MON_AW+1) then wp <= wp + 1; else ovf_seen <= '1'; end if;
      end if;
      if txfull_i = '1' then txfull_seen <= '1'; end if;
      if monitor_rxread = '1' and cf_empty = '0' then crp <= crp + 1; end if;
      -- event stamps (first edge since clear, except T_OBS = last rising edge)
      if st(5) = '1' and st_d(5) = '0' then t_obs <= cyc; end if;
      if st(3) = '1' and st_d(3) = '0' then n_corr <= n_corr + 1;
        if got_cr = '0' then t_corr_r <= cyc; got_cr <= '1'; end if; end if;
      if st(3) = '0' and st_d(3) = '1' and got_cf = '0' then t_corr_f <= cyc; got_cf <= '1'; end if;
      if st(7) = '1' and st_d(7) = '0' then n_unc <= n_unc + 1;
        if got_un = '0' then t_unc <= cyc; got_un <= '1'; end if; end if;
      if st(2) = '0' and st_d(2) = '1' then n_inj <= n_inj + 1; end if;
      if st(0) /= st_d(0) then n_hb <= n_hb + 1; end if;
      -- AXI write
      if s_awvalid = '1' and aw_ok = '0' and bvalid_i = '0' then awaddr_q <= s_awaddr; aw_ok <= '1'; end if;
      if s_wvalid = '1' and w_ok = '0' and bvalid_i = '0' then wdata_q <= s_wdata; w_ok <= '1'; end if;
      if aw_ok = '1' and w_ok = '1' then
        aw_ok <= '0'; w_ok <= '0'; bvalid_i <= '1';
        a := to_integer(unsigned(awaddr_q(5 downto 2)));
        case a is
          when 0 => inj_lo <= wdata_q;
          when 1 => inj_hi <= wdata_q(7 downto 0);
          when 2 =>
            if wdata_q(0) = '1' then strobe <= '1'; t_cmd <= cyc; end if;
            if wdata_q(1) = '1' then
              got_cr <= '0'; got_cf <= '0'; got_un <= '0'; n_corr <= (others => '0'); n_unc <= (others => '0');
              n_inj <= (others => '0'); txfull_seen <= '0'; ovf_seen <= '0';
              t_corr_r <= (others => '0'); t_corr_f <= (others => '0'); t_unc <= (others => '0');
            end if;
            if wdata_q(2) = '1' then rp <= wp; end if;
          when 12 =>
            if cf_full = '0' then cram(to_integer(cwp(3 downto 0))) <= wdata_q(7 downto 0); cwp <= cwp + 1; end if;
          when others => null;
        end case;
      end if;
      if bvalid_i = '1' and s_bready = '1' then bvalid_i <= '0'; end if;
      -- AXI read
      if s_arvalid = '1' and rvalid_i = '0' then
        rvalid_i <= '1';
        rdata_i <= (others => '0');
        case to_integer(unsigned(s_araddr(5 downto 2))) is
          when 0  => rdata_i <= inj_lo;
          when 1  => rdata_i(7 downto 0) <= inj_hi;
          when 3  => rdata_i(7 downto 0) <= st; rdata_i(8) <= mf_empty; rdata_i(9) <= cf_full;
                     rdata_i(10) <= txfull_seen; rdata_i(11) <= ovf_seen; rdata_i(31 downto 16) <= std_logic_vector(n_hb);
          when 4  => rdata_i <= std_logic_vector(cyc);
          when 5  => rdata_i <= std_logic_vector(t_cmd);
          when 6  => rdata_i <= std_logic_vector(t_obs);
          when 7  => rdata_i <= std_logic_vector(t_corr_r);
          when 8  => rdata_i <= std_logic_vector(t_corr_f);
          when 9  => rdata_i <= std_logic_vector(t_unc);
          when 10 => rdata_i <= std_logic_vector(n_unc) & std_logic_vector(n_corr);
          when 11 => -- pop one monitor byte
            if mf_avail = '1' then
              rdata_i(7 downto 0) <= head; rdata_i(8) <= '1'; rp <= rp + 1;
            end if;
          when 13 => rdata_i(15 downto 0) <= std_logic_vector(n_inj);
          when 15 => rdata_i <= x"5E4A0001";
          when others => null;
        end case;
      end if;
      if rvalid_i = '1' and s_rready = '1' then rvalid_i <= '0'; end if;
      if aresetn = '0' then
        aw_ok <= '0'; w_ok <= '0'; bvalid_i <= '0'; rvalid_i <= '0';
        wp <= (others => '0'); rp <= (others => '0'); cwp <= (others => '0'); crp <= (others => '0');
      end if;
    end if;
  end process;
end architecture;
