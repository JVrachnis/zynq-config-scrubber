#!/usr/bin/env bash
# 2026-11-27: outputs in build_out/, nice 19 / 1 job / maxThreads 2; archive via --adopt (no 2nd Vivado), --root sem-ip (no git in the repo).
# The board.lock guard below only refuses to start; the 2026-11-27 builds were launched by hand (sem_build.tcl direct).
# run_builds.sh [SEM_ER] [SEM_R]   - Friday, AFTER the r119d run has ended (never while a campaign polls JTAG).
# Builds each configuration, then archives it with the repo's archive_build.sh (read-only use; output to
# sem-ip/builds/<name>_<rev>/ with .bit .ll .ebd .msk MANIFEST - what sem_rb_event_cycle.sh and sem_lists.py need).
set -u
H=$(cd "$(dirname "$0")/.." && pwd); REPO=/home/jvra/Unipi/fpgaMaster-int
VIV=/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin
[ -e /tmp/board.lock ] && echo "NOTE: /tmp/board.lock exists ($(cat /tmp/board.lock)) - a campaign may be running; builds load the host" && exit 1
[ $# -eq 0 ] && set -- SEM_ER SEM_R
for name in "$@"; do
  case $name in SEM_ER) mode=enhanced_repair;; SEM_R) mode=repair;; *) echo "unknown $name"; exit 2;; esac
  log=$H/build_out/out_$name/build.log; mkdir -p $H/build_out/out_$name
  ( cd $H/build_out/out_$name && nice -n 19 $VIV/vivado -mode batch -nojournal -log $H/build_out/out_$name/vivado.log \
      -source $H/build/sem_build.tcl -tclargs $name $mode 1 ) > $log 2>&1
  grep -a "SEMCFG\|PS7 FCLK0\|TOP generated\|IMPL:\|SEMBUILD DONE\|^ERROR" $log
  run=$(sed -n 's/.*run=\([^ ]*\).*/\1/p' $H/build_out/out_$name/BUILD.txt 2>/dev/null)
  if [ -f "$H/build_out/out_$name/$name.bit" ] && [ -n "$run" ]; then
    A=$H/build_out/adopt_$name; mkdir -p $A; for e in bit ll ebd msk; do ln -sf $H/build_out/out_$name/$name.$e $A/design.$e; done
    $REPO/vivado/archive_build.sh $name --root $H --adopt $A --run "$run" --bit "$H/build_out/out_$name/$name.bit" \
      --dcp "$H/build_out/out_$name/${name}_routed.dcp" --dest $H/builds --rev "sem-ip-$(date +%Y%m%d)" > $H/build_out/out_$name/archive.log 2>&1 \
      && echo "$name archived: $(ls -d $H/builds/${name}_*)" || echo "$name: archive_build FAILED ($H/build_out/out_$name/archive.log)"
    # PS7 identity check: the SEM build must use the same ps7_init as the scrubber build
    p=$(find $H/build_out/proj_$name -name ps7_init.tcl | head -1)
    q=$REPO/vivado/scrubber2025/scrubber2025.gen/sources_1/bd/scrubber_injection/ip/scrubber_injection_processing_system7_0_0/ps7_init.tcl
    if cmp -s "$p" "$q"; then echo "$name ps7_init identical to the scrubber build"; else echo "$name ps7_init DIFFERS ($p) - sem_lib.tcl uses the SEM one"; fi
  else echo "$name: BUILD FAILED (see $log)"; fi
done
