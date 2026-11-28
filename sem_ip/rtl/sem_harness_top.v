// sem_harness_top.v - SEM 4.1 controller + ICAPE2 + FRAME_ECCE2 + AXI harness (thesis-extras/sem-ip, NOT BUILT YET)
// Primitive settings copied from the IP's own example design (sem_0_sem_cfg.v, Vivado 2025.2):
// FRAME_ECCE2 FARSRC="EFAR", ICAPE2 X32. clk = FCLK0 (100 MHz, already on a BUFG from the PS) = icap_clk.
`timescale 1 ps / 1 ps
module sem_harness_top (
  input  wire        clk,
  input  wire        aresetn,
  input  wire [5:0]  s_awaddr, input wire s_awvalid, output wire s_awready,
  input  wire [31:0] s_wdata,  input wire [3:0] s_wstrb, input wire s_wvalid, output wire s_wready,
  output wire [1:0]  s_bresp,  output wire s_bvalid, input wire s_bready,
  input  wire [5:0]  s_araddr, input wire s_arvalid, output wire s_arready,
  output wire [31:0] s_rdata,  output wire [1:0] s_rresp, output wire s_rvalid, input wire s_rready
);
  wire st_hb, st_init, st_obs, st_corr, st_class, st_inj, st_ess, st_unc;
  wire [7:0] mon_txdata, mon_rxdata; wire mon_txwrite, mon_txfull, mon_rxread, mon_rxempty;
  wire inj_strobe; wire [39:0] inj_address;
  wire [31:0] icap_o, icap_i; wire icap_csib, icap_rdwrb, icap_request;
  wire fecc_crcerr, fecc_eccerr, fecc_eccerrsingle, fecc_syndromevalid;
  wire [12:0] fecc_syndrome; wire [25:0] fecc_far; wire [4:0] fecc_synbit; wire [6:0] fecc_synword;

  sem_0 u_sem (
    .status_heartbeat(st_hb), .status_initialization(st_init), .status_observation(st_obs),
    .status_correction(st_corr), .status_classification(st_class), .status_injection(st_inj),
    .status_essential(st_ess), .status_uncorrectable(st_unc),
    .monitor_txdata(mon_txdata), .monitor_txwrite(mon_txwrite), .monitor_txfull(mon_txfull),
    .monitor_rxdata(mon_rxdata), .monitor_rxread(mon_rxread), .monitor_rxempty(mon_rxempty),
    .inject_strobe(inj_strobe), .inject_address(inj_address),
    .icap_o(icap_o), .icap_csib(icap_csib), .icap_rdwrb(icap_rdwrb), .icap_i(icap_i),
    .icap_clk(clk), .icap_request(icap_request), .icap_grant(1'b1),
    .fecc_crcerr(fecc_crcerr), .fecc_eccerr(fecc_eccerr), .fecc_eccerrsingle(fecc_eccerrsingle),
    .fecc_syndromevalid(fecc_syndromevalid), .fecc_syndrome(fecc_syndrome), .fecc_far(fecc_far),
    .fecc_synbit(fecc_synbit), .fecc_synword(fecc_synword));

  FRAME_ECCE2 #(.FRAME_RBT_IN_FILENAME("NONE"), .FARSRC("EFAR")) u_frame_ecc (
    .CRCERROR(fecc_crcerr), .ECCERROR(fecc_eccerr), .ECCERRORSINGLE(fecc_eccerrsingle), .FAR(fecc_far),
    .SYNBIT(fecc_synbit), .SYNDROME(fecc_syndrome), .SYNDROMEVALID(fecc_syndromevalid), .SYNWORD(fecc_synword));

  ICAPE2 #(.DEVICE_ID(32'hFFFFFFFF), .SIM_CFG_FILE_NAME("NONE"), .ICAP_WIDTH("X32")) u_icap (
    .O(icap_o), .CLK(clk), .CSIB(icap_csib), .I(icap_i), .RDWRB(icap_rdwrb));

  sem_axi_harness u_harness (
    .clk(clk), .aresetn(aresetn),
    .s_awaddr(s_awaddr), .s_awvalid(s_awvalid), .s_awready(s_awready),
    .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wvalid(s_wvalid), .s_wready(s_wready),
    .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
    .s_araddr(s_araddr), .s_arvalid(s_arvalid), .s_arready(s_arready),
    .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rvalid(s_rvalid), .s_rready(s_rready),
    .status_heartbeat(st_hb), .status_initialization(st_init), .status_observation(st_obs),
    .status_correction(st_corr), .status_classification(st_class), .status_injection(st_inj),
    .status_essential(st_ess), .status_uncorrectable(st_unc),
    .monitor_txdata(mon_txdata), .monitor_txwrite(mon_txwrite), .monitor_txfull(mon_txfull),
    .monitor_rxdata(mon_rxdata), .monitor_rxread(mon_rxread), .monitor_rxempty(mon_rxempty),
    .inject_strobe(inj_strobe), .inject_address(inj_address));
endmodule
