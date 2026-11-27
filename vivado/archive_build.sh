#!/usr/bin/env bash
# archive_build.sh <name> [options]      - keep everything a campaign needs to be attributable.
#
# After ANY implementation run this once. It copies, into builds/<name>_<githash>[+dirty]/ :
#   <name>.bit  <name>.ltx (if any)  <name>_routed.dcp
#   <name>.ll.xz  <name>.ebd.xz  <name>.msk      (logic-location, essential-bits, readback mask)
#   timing_summary.rpt  utilization.rpt  rtl.diff (uncommitted RTL/XDC edits the build contained)
#   MANIFEST.txt   git revision, tool version, date, sha256 of every file, sha256 of the
#                  bitstream PAYLOAD (FDRI data: the header carries a timestamp)
# The .ll/.ebd/.msk are generated from the routed checkpoint (write_bitstream) and accepted
# ONLY if the bitstream written with them has the same payload as the archived .bit -
# otherwise exit 3 (maps of another placement are worse than no maps; ANALYSIS.md §6).
#
# Options
#   --run DIR        implementation run directory (default vivado/scrubber2025/scrubber2025.runs/impl_1)
#   --root DIR       repository the build was made in (default: this script's repo) - for worktree builds
#   --dest DIR       archive root (default <main repo>/builds)
#   --adopt DIR      take design.bit/.ll/.ebd/.msk from DIR instead of running Vivado
#                    (same payload check). Use with --bit and optionally --dcp.
#   --bit FILE       the bitstream to archive (default <run>/scrubber_injection_wrapper.bit)
#   --dcp FILE       routed checkpoint (default <run>/scrubber_injection_wrapper_routed.dcp)
#   --rev TEXT       override the revision label (e.g. the commit a night build came from)
#   --no-maps        archive without .ll/.ebd/.msk (says so in the MANIFEST)
#   --dry-run        print what would be done, touch nothing
#   --selftest       payload-comparison unit check (needs bitstream/night_*.bit), no Vivado
#
# Tracked vs ignored: builds/ is meant to be TRACKED in git (about 10 MB per build: the
# .ll and .ebd are xz-compressed, 90 MB -> ~3 MB). builds/.gitignore (written on first use)
# ignores only uncompressed *.ll / *.ebd and Vivado scratch.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); MAIN=$(cd "$HERE/.." && pwd)
VIV=${VIV:-/mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/bin}
payload_sha() { python3 - "$1" <<'PY'
import sys, hashlib
sys.path.insert(0, sys.argv[0] and "." or ".")
d = open(sys.argv[1], "rb").read(); i = d.find(b"\xaa\x99\x55\x66")
print(hashlib.sha256(d[i:]).hexdigest() if i >= 0 else "NOSYNC")
PY
}
if [ "${1:-}" = "--selftest" ]; then
  a=$MAIN/bitstream/night_s4g64.bit; b=$MAIN/bitstream/night_test.bit; t=$(mktemp)
  python3 -c "
import sys; d=open(sys.argv[1],'rb').read(); i=d.find(b'\xaa\x99\x55\x66'); open(sys.argv[2],'wb').write(b'another header 2026' + d[i-16:])" "$a" "$t"     # same payload, different header
  s1=$(payload_sha "$a"); s2=$(payload_sha "$t"); s3=$(payload_sha "$b"); rm -f "$t"
  echo "payload sha s4g64            : ${s1:0:16}"
  echo "same payload, other header   : ${s2:0:16}  -> $([ "$s1" = "$s2" ] && echo MATCH || echo DIFFER)"
  echo "night_test (other placement) : ${s3:0:16}  -> $([ "$s1" = "$s3" ] && echo MATCH || echo 'DIFFER (maps would be refused, exit 3)')"
  [ "$s1" = "$s2" ] && [ "$s1" != "$s3" ] && { echo "archive_build selftest ok"; exit 0; }
  echo "archive_build selftest FAILED"; exit 1
fi
name=${1:?usage: archive_build.sh <name> [options]}; shift
ROOT=$MAIN; RUN=""; RUNSET=0; DEST=$MAIN/builds; ADOPT=""; BIT=""; DCP=""; REV=""; MAPS=1; DRY=0
while [ $# -gt 0 ]; do case $1 in
  --run) RUN=$2; RUNSET=1; shift 2;; --root) ROOT=$2; shift 2;; --dest) DEST=$2; shift 2;; --adopt) ADOPT=$2; shift 2;;
  --bit) BIT=$2; shift 2;; --dcp) DCP=$2; shift 2;; --rev) REV=$2; shift 2;; --no-maps) MAPS=0; shift;;
  --dry-run) DRY=1; shift;; *) echo "unknown option $1"; exit 2;; esac; done
[ -z "$RUN" ] && RUN=$ROOT/vivado/scrubber2025/scrubber2025.runs/impl_1
[ -z "$BIT" ] && BIT=$RUN/scrubber_injection_wrapper.bit
[ -z "$DCP" ] && [ -z "$ADOPT" ] && DCP=$RUN/scrubber_injection_wrapper_routed.dcp   # adopt mode: only an explicit --dcp
[ -f "$BIT" ] || { echo "archive_build: no bitstream $BIT"; exit 2; }
if [ -z "$REV" ]; then
  REV=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo nogit)
  git -C "$ROOT" diff --quiet -- rtl vivado/scrubber2025/scrubber2025.srcs 2>/dev/null || REV="$REV+dirty"
fi
D=$DEST/${name}_$REV
echo "archive_build: $name -> $D"
echo "  bit=$BIT"; echo "  dcp=$DCP $([ -f "$DCP" ] || echo '(MISSING)')"; echo "  maps=$([ $MAPS = 1 ] && { [ -n "$ADOPT" ] && echo "adopt $ADOPT" || echo "generate from dcp"; } || echo none)"
[ $DRY = 1 ] && { echo "  (dry run - nothing written)"; exit 0; }
if [ -e "$D/MANIFEST.txt" ] && [ -z "${FORCE:-}" ]; then echo "archive_build: $D already archived (FORCE=1 to redo)"; exit 0; fi
mkdir -p "$D"
[ -e "$DEST/.gitignore" ] || printf '# builds/ is tracked; only uncompressed maps and tool scratch are ignored\n*.ll\n*.ebd\n*.ebc\n.Xil/\n*.jou\n*_maps.log\nmaps_tmp/\n' > "$DEST/.gitignore"
cp "$BIT" "$D/$name.bit"
[ -f "${BIT%.bit}.ltx" ] && cp "${BIT%.bit}.ltx" "$D/$name.ltx"
[ -f "$DCP" ] && cp "$DCP" "$D/${name}_routed.dcp"
if [ -z "$ADOPT" ] || [ $RUNSET = 1 ]; then      # adopted artefacts: the run directory holds some OTHER build
  cp "$RUN"/*timing_summary_routed.rpt "$D/timing_summary.rpt" 2>/dev/null
  cp "$RUN"/*utilization_placed.rpt "$D/utilization.rpt" 2>/dev/null
  git -C "$ROOT" diff -- rtl vivado/scrubber2025/scrubber2025.srcs > "$D/rtl.diff" 2>/dev/null; [ -s "$D/rtl.diff" ] || rm -f "$D/rtl.diff"
fi
want=$(payload_sha "$D/$name.bit"); mapstat="none"
if [ $MAPS = 1 ]; then
  T=$D/maps_tmp; mkdir -p "$T"
  if [ -n "$ADOPT" ]; then cp "$ADOPT"/design.bit "$ADOPT"/design.ll "$ADOPT"/design.ebd "$ADOPT"/design.msk "$T/" 2>/dev/null
  elif [ -f "$DCP" ]; then
    cat > "$T/maps.tcl" <<EOT
open_checkpoint $D/${name}_routed.dcp
set_property BITSTREAM.SEU.ESSENTIALBITS yes [current_design]
write_bitstream -force -logic_location_file -mask_file $T/design.bit
EOT
    ( cd "$T" && "$VIV/vivado" -mode batch -nojournal -log "$D/${name}_maps.log" -source "$T/maps.tcl" > /dev/null 2>&1 )
  fi
  if [ -f "$T/design.bit" ] && [ -f "$T/design.ebd" ]; then
    got=$(payload_sha "$T/design.bit")
    if [ "$got" != "$want" ]; then
      echo "archive_build: MAPS DO NOT MATCH THE BITSTREAM (payload ${got:0:16} != ${want:0:16}) - not archived"; rm -rf "$T"
      echo "maps: REFUSED (payload mismatch)" > "$D/MAPS_REFUSED"; exit 3
    fi
    xz -T0 -c "$T/design.ll" > "$D/$name.ll.xz"; xz -T0 -c "$T/design.ebd" > "$D/$name.ebd.xz"; cp "$T/design.msk" "$D/$name.msk"
    mapstat="ok (payload identical to $name.bit)"
  else mapstat="FAILED (no checkpoint or write_bitstream failed)"; fi
  rm -rf "$T"
fi
{
  echo "name: $name"; echo "revision: $REV   (repo $ROOT, branch $(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null))"
  echo "archived: $(date '+%F %T')   bitstream mtime: $(date -r "$BIT" '+%F %T')"
  echo "tool: $("$VIV/vivado" -version 2>/dev/null | head -1)"
  echo "bit_payload_sha256: $want"; echo "maps: $mapstat"
  echo "wns: $(grep -m1 -A2 'WNS(ns)' "$D/timing_summary.rpt" 2>/dev/null | tail -1 | awk '{print $1}')"
  echo "files:"; ( cd "$D" && sha256sum $(ls | grep -v MANIFEST.txt) | sed 's/^/  /' )
} > "$D/MANIFEST.txt"
cat "$D/MANIFEST.txt" | head -8
case "$mapstat" in ok*|none) exit 0;; *) exit 4;; esac
