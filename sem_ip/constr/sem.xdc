# sem.xdc - SEM build constraints (from the IP's example design sem_0_sem_example.xdc, Vivado 2025.2,
# with the example's I/O pin constraints dropped: this build has no PL I/O; the clock is the PS FCLK0,
# constrained by the PS7 IP). NOT BUILT YET.
set_max_delay 9.0 -from [get_pins -hier -filter {NAME =~ */u_frame_ecc/*}] -quiet -datapath_only
set_property LOC FRAME_ECC_X0Y0 [get_cells -hier -filter {NAME =~ */u_frame_ecc}]
set_property LOC ICAP_X0Y1      [get_cells -hier -filter {NAME =~ */u_icap}]
create_pblock SEM_CONTROLLER
resize_pblock [get_pblocks SEM_CONTROLLER] -add {SLICE_X14Y25:SLICE_X25Y49 RAMB18_X1Y10:RAMB18_X1Y19 RAMB36_X1Y5:RAMB36_X1Y9}
add_cells_to_pblock [get_pblocks SEM_CONTROLLER] [get_cells -hier -filter {NAME =~ */u_sem}]
# the harness is placed freely (not charged to SEM); keep it out of the SEM pblock area
# bitstream options identical to the scrubber build's defaults (no POST_CRC: SEM must own error handling)
set_property BITSTREAM.SEU.ESSENTIALBITS YES [current_design]
