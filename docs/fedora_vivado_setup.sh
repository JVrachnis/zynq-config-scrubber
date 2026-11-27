#!/usr/bin/env bash
# Vivado 2025.2 setup on Fedora — run AFTER downloading the installer (see step 0 below).
# Parts needing root are clearly marked. Everything else runs as you.
#
# Step 0 (manual, browser): log in to your AMD account and download
#   "FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_*_Lin64.bin"  (Linux Self Extracting Web Installer)
# from https://www.amd.com/en/support/downloads/adaptive-socs-and-fpgas/development-tools/2025-2.html
# Save it to /mnt/HDDRStorage/xilinx/downloads/
set -euo pipefail

XDIR=/mnt/HDDRStorage/xilinx
INSTALLER=$(ls -t "$XDIR"/downloads/FPGAs_AdaptiveSoCs_Unified*Lin64.bin 2>/dev/null | head -1 || true)

step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }

step "1. System packages (needs root — run this line yourself if script isn't root)"
if [ "$(id -u)" -eq 0 ] || sudo -n true 2>/dev/null; then
  sudo dnf install -y ncurses-compat-libs libxcrypt-compat libnsl gtk3 \
       libX11 libXext libXrender libXtst libXi fontconfig \
       dejavu-sans-fonts google-noto-sans-fonts libusb1 xterm
else
  echo "  Run manually:  sudo dnf install -y ncurses-compat-libs libxcrypt-compat xterm libusb1"
  echo "  (libnsl, gtk3, X libs and fonts are already present on this box)"
fi

step "2. Installer"
if [ -z "$INSTALLER" ]; then
  echo "  Installer not found in $XDIR/downloads — do step 0 first, then re-run."
  exit 1
fi
chmod +x "$INSTALLER"
echo "  Found: $INSTALLER"
echo "  Launching GUI installer. Choose:"
echo "   - Product: Vitis (bundles Vivado)  |  Edition: -- no licence needed on 2025.2 --"
echo "   - Devices: ONLY '7 Series' + 'SoCs -> Zynq-7000'  (saves ~60 GB)"
echo "   - Install path: $XDIR/Xilinx"
echo "   - Keep 'Install Cable Drivers' ticked (it will sudo-prompt at the end)"
"$INSTALLER"

step "3. Cable drivers (needs root; only if the installer didn't do it)"
DRV="$XDIR/Xilinx/2025.2/Vivado/data/xicom/cable_drivers/lin64/install_script/install_drivers/install_drivers"
if [ -x "$DRV" ]; then
  echo "  Run:  sudo $DRV && sudo udevadm control --reload-rules && sudo udevadm trigger"
fi
echo "  Then:  sudo usermod -aG dialout $USER   # USB-UART on the Zybo; re-login after"

step "4. Zybo Z7-10 board files (already staged at $XDIR/zybo-z7-10)"
BF="$XDIR/Xilinx/2025.2/Vivado/data/boards/board_files"
mkdir -p "$BF" 2>/dev/null && cp -r "$XDIR/zybo-z7-10" "$BF"/ \
  && echo "  Installed to $BF/zybo-z7-10" \
  || echo "  Copy manually after install:  cp -r $XDIR/zybo-z7-10 $BF/"

step "5. Shell alias (add to ~/.bashrc)"
echo "  alias vivado-env='source $XDIR/Xilinx/2025.2/Vivado/settings64.sh'"
echo "  Deliberately NOT auto-sourced: Vivado's settings64.sh hijacks libstdc++/ssl paths."

step "Done. Smoke test: vivado-env && vivado &  -> open a copy of bram_test first (see ZYBO_Z7_REVIVAL.md §6)"
