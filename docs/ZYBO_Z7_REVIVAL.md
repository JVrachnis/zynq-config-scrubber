# Zybo Z7-10 project revival — inventory + toolchain install

Target device: **xc7z010clg400-1**, board part `digilentinc.com:zybo-z7-10:part0:1.0`.
Project family: Internal Configuration Scrubber / ICAP fault injector (Univ. of Piraeus, SYSYFOS, 2019–2021).

---

## 1. The headline: do NOT install 2026.1

From **Vivado 2026.1** onward AMD replaced the free Standard Edition with a tiered model
(BASIC / CORE / PRO / ENTERPRISE / GOLD). **The free BASIC tier is Windows-only.** On Linux the
cheapest tier that runs natively is CORE, ~$1,200–1,800/year.

**Vivado 2025.2 Standard Edition is the last release that is free, licence-free, and native on Linux.**
It still supports xc7z010. That is what you should install. Grab it now — AMD archives stay up, but
don't count on the free-tier download surviving forever.

Fallback if 2025.2 chokes on the old block designs: **2019.2**, which is what `project_4` was built with
and the last version with the classic SDK. Details in §6.

---

## 2. What you actually have, and where

### Local — `/mnt/HDDRStorage/backup/project/`

| File | Note |
|---|---|
| `fpgaCern.tar.gz` (8.0 GB) | CERN/GSI radiation-test **data + Python analysis**, includes a `.git` repo with branches `master_jvra`, `origin/julian`. Thousands of `.rbd` readback files. **No VHDL.** |
| `find_errors_test2.py` | Standalone copy of the readback error-analysis script. |

So: the folder you pointed at is the *data analysis* half of the project, not the RTL.

### Local — `/mnt/HDDRStorage/Deep Storage/old stuff/Windows/`

Complete Vivado project trees (unpacked, buildable):

| Project | Vivado | Part / Board | Contents |
|---|---|---|---|
| `bram_test/` | 2018.3 | xc7z010 + zybo-z7-10 | PS7 + AXI BRAM ctrl + BRAM gen, **bitstream built** |
| `test_bram2/` | 2018.3 | xc7z010 + zybo-z7-10 | PS7 + 2× AXI BRAM ctrl, bitstream built |
| `project_4/` | **2019.2** | xc7z010 (no board part set) | PS7 design + `design_1_wrapper.xsa` + `.bit` + SDK app `123_system` |
| `workspace/` | 2018.3 SDK | — | SDK apps: `address_ctrl`, `fault_injection`, `tt`, `test` + 4 hw platforms (`system.hdf`, `.bit`) |
| `vivado_ip/2015_2_zynq_sources/lab3/` | 2015.2 | — | Old lab, has `lab3_zybo.xdc` |

Archives (not yet unpacked — no `unrar` in my sandbox, unpack these yourself):

- `Fault_Injection_V0.2_vivado18.3.rar` (48 MB) — also duplicated in `Windows/Downloads/`
- `Parity_calculator.rar` (42 MB)
- `lab3.zip`, `project_1.rar`, `project_1.zip`

Loose RTL in `Windows/Downloads/` and `Windows/AppData/{Xilinx,Roaming/Xilinx}/Vivado/`:

`scrubber_ip.vhd` (V. Vlagkoulis, © Univ. of Piraeus 2020 — the top-level IP core),
`golden_parity_mem.vhd`, `packet_formatter.vhd` (×5 revisions), `icape_controller.vhd`,
`icape_common.vhd`, `dual_port_mem.vhd`, `STD_FIFO.vhd`, plus `internal_mem.vhd`,
`truedualportmem.vhd`, `LFSR.vhd`, `idcode_rd.vhd` in `old stuff/Downloads/`.

**Useful support files already on disk** (saves you two downloads):

- `old stuff/Downloads/vivado-boards-master.zip` — contains `new/board_files/zybo-z7-10/A.0/`
- `old stuff/Downloads/Zybo-Z7-Master.zip` → `Zybo-Z7-Master.xdc` (master constraints)
- `Windows/Downloads/Zybo-Z7-Master.xdc` (already extracted)
- `Windows/Downloads/main.bit`, `onchiplogic.xdc`
- `usb_driver/` — Digilent/FTDI Windows driver package (Windows only, irrelevant on Linux)

**Installers already downloaded** (all Windows except one):

- `Windows/Downloads/Xilinx_Unified_2019.2_1106_2127_Win64.exe`
- `Windows/Downloads/Xilinx_Vivado_SDK_Web_2018.3_...Win64.exe`, `..._2019.1_...Win64.exe`
- `old stuff/Downloads/Xilinx_Vivado_SDK_2016.4_0124_1_Lin64.bin` ← the only Linux one, too old

**Old licences** — `old stuff/Downloads/Xilinx.lic` and `Windows/AppData/XilinxLicense/Xilinx.lic`.
Both are node-locked to `HOSTID=1c1b0d16c24d` (a MAC from a machine you probably no longer have) and
only cover ISE_WebPACK / ISE_Embedded / SDK / Analyzer up to FlexLM date `2020.12`. **Useless for
Vivado 2025.2**, which needs no licence at all. Keep them only in case you fall back to 2019.2 and
want to try re-hosting.

### Google Drive

Folder `1HYBbZk…` — **20 full Vivado project trees**, the most complete copy of the RTL:

`ScrubberV2.0` (newest, 2021-08-09) · `scrubberV0.5` · `scrubberV0.4` · `Scrubber_v0.3` ·
`Scrubber_V0.2_vivado18.3` · `Scrubber_V0.1_vivado18.3` · `Scrubber_SEC_V0.2_vivado18.3` ·
`Scrubber_SEC_v0.1_vivado18.3` · `scrubber_tb` · `sim_Frame_ecc` · `Fault_Injection_V0.2_vivado18.3` ·
`Parity_calculator` · `ICAP_INJ` · `ICAP_Test` · `ICAPE2` · `frame_group_test` · `project_1` ·
`project_3` · `lab1` · `lab3`

**`ScrubberV2.0` is your best starting point** — newest, and the only one that postdates the final
architecture spec.

Folder `1zA5V…` — the source tree by module, plus the write-up:
`icap_controller`, `icap_arbiter`, `parity_calculator`, `calc_parity_mem`, `golden_parity_mem`,
`syndrome_handler`, `edc_algorithm`, `mem_blocks`, `fault_injection`, `injection_PS`,
`src for review`, and `FPGA_Scrubber_Full_Report.docx`.

Elsewhere in Drive there are more `ICAP` / `ICAP_INJ` / `ICAP_COM` trees plus a pile of
`Vivado-<pid>-<host>` crash/journal dirs (safe to ignore).

### Gmail

No VHDL in email — the RTL lived on disk. But there is high-value context:

- **2019-10-26**, V. Vlagkoulis, *"RE: Zynq-JTAG project"* (22 MB) — the founding architecture spec.
- **2019-07-11**, *"JTAG Configuration Controller"* — board bring-up: *bridge **JP3** so the Zybo Z7
  boots in Independent JTAG mode*.
- **2019-07-11**, *"Xilinx Application Note - axi2jtag controller"* (1.7 MB attachment).
- **2019-12-17**, *"VHDL guidelines"* — the ESA coding standard the code follows.
- **2020-01-21/22**, *"External Scrubber Specification (PS)"* — spec + your own interface
  implementation notes.
- **2019-04-22**, *"JTAG Standard"* — pointers to **UG470 ch. 3 & 10** and **UG585 ch. 27.7**.
- **2020-09-16**, *"Fwd: Φωτογραφίες του εξοπλισμού"* — **photos of your actual bench setup**, useful
  for redoing the wiring.
- **2020-02-22**, M. Psarakis, *"Xilinx Vivado license"* — academic System Edition licences,
  **expired 31.12.2020**.
- Paper: *"Single Event Effects Characterization of the Programmable Logic of Xilinx Zynq-7000 FPGA
  using Very/Ultra-High Energy Heavy Ions"* (IEEE TNS), Vlagkoulis, Sari, **Vrachnis**, Antonopoulos et al.

If the RTL turns out to be incomplete, **V. Vlagkoulis** (`v.vlagkoulis@gmail.com`) and
**G. Antonopoulos** (`a.george1998@hotmail.com`) are the two people most likely to still have a copy.

---

## 3. Install Vivado 2025.2 Standard Edition (Linux)

### Get the installer

1. Create/log in to an AMD account at <https://account.amd.com>.
2. Go to **Adaptive SoCs & FPGA Design Tools Downloads → 2025.2**
   (<https://www.amd.com/en/support/downloads/adaptive-socs-and-fpgas/development-tools/2025-2.html>).
3. Download the **Linux Self Extracting Web Installer**:
   `FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_*_Lin64.bin`

Disk: budget **~120 GB** during install, ~60–80 GB after, if you take Vivado + Vitis + Zynq-7000.
Put it somewhere with room — e.g. `/mnt/HDDRStorage/xilinx/`.

### Prerequisites — Arch

```bash
sudo pacman -S --needed gcc-libs glibc libxcrypt-compat ncurses libx11 libxext \
    libxrender libxtst libxi fontconfig ttf-dejavu noto-fonts nss libusb unzip
# AUR (yay/paru): Vivado still wants libtinfo.so.5 in places
yay -S ncurses5-compat-libs
```

### Prerequisites — Fedora

```bash
sudo dnf install ncurses-compat-libs libnsl libxcrypt-compat gtk3 nss \
    libX11 libXext libXrender libXtst libXi fontconfig dejavu-sans-fonts \
    google-noto-sans-fonts libusb1 unzip
```

### Run the installer

```bash
chmod +x FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_*_Lin64.bin
./FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_*_Lin64.bin
```

In the GUI:

- Product: **Vitis Unified Software Platform** (this bundles Vivado; pick it since you want the
  SDK-equivalent for the PS-side code). If you only ever want RTL, pick **Vivado** → **Standard**.
- Edition: **Standard** — *no licence file required*.
- Devices: tick **7 Series** and **SoCs (Zynq-7000)**. Untick UltraScale, UltraScale+, Versal,
  Alveo — saves ~60 GB.
- Install path: `/mnt/HDDRStorage/xilinx/Xilinx` (or `/tools/Xilinx`).
- Leave **"Install cable drivers"** ticked.

If the installer is glacial, the `xsetup -b ConfigGen` / `-b Install --agree ... --config` batch flow
works and is scriptable — see `xsetup --help` in the extracted installer dir.

### Sourcing the tools

```bash
source /mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/settings64.sh
# for the software side:
source /mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vitis/settings64.sh
```

Add an alias rather than putting this in `.bashrc` — Vivado's `settings64.sh` prepends its own
`libstdc++`, `libssl`, etc. and will quietly break unrelated builds in that shell.

---

## 4. JTAG / cable drivers on Linux

The Zybo Z7 has an on-board FTDI-based **JTAG-SMT2** bridge, so you need udev rules, not a kernel
module.

```bash
cd /mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/data/xicom/cable_drivers/lin64/install_script/install_drivers
sudo ./install_drivers
```

That drops `52-xilinx-*.rules` and Digilent's rules into `/etc/udev/rules.d/`. Then:

```bash
sudo udevadm control --reload-rules && sudo udevadm trigger
```

Group membership for the USB-UART on the same connector:

- **Arch**: `sudo usermod -aG uucp,plugdev $USER`
- **Fedora**: `sudo usermod -aG dialout,plugdev $USER`

Log out and back in. Verify:

```bash
lsusb | grep -i future   # Future Technology Devices / Digilent
ls /dev/ttyUSB*
```

If Vivado's Hardware Manager still can't see the board, install Digilent's **Adept 2 Runtime**
(<https://digilent.com/reference/software/adept/start>) — it ships the same rules plus `dftdrvdtch`.

### Board jumpers

- **JP5** → `JTAG` position, to boot the PL over JTAG rather than QSPI/SD.
- **JP3** → bridged, if you are reproducing the *Independent JTAG mode* setup described in the
  2019-07-11 email (master/slave JTAG on the same Zybo).

---

## 5. Board files

Vivado 2025.2 does **not** ship Digilent board definitions. Two options:

**A. Use the copy you already have** (fastest):

```bash
mkdir -p /mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/data/boards/board_files
cd /tmp && unzip "/mnt/HDDRStorage/Deep Storage/old stuff/Downloads/vivado-boards-master.zip"
cp -r vivado-boards-master/new/board_files/zybo-z7-10 \
      /mnt/HDDRStorage/xilinx/Xilinx/2025.2/Vivado/data/boards/board_files/
```

**B. Use the modern XHub store**: in Vivado, *Tools → Vivado Store → Boards*, search "Zybo Z7-10",
click install. This gives a newer board revision string; if the old `.xpr` expects
`digilentinc.com:zybo-z7-10:part0:1.0` exactly, option A is safer.

Master constraints (`Zybo-Z7-Master.xdc`) are already at
`Deep Storage/old stuff/Windows/Downloads/Zybo-Z7-Master.xdc` — copy in and uncomment the pins you use.

---

## 6. Opening the old projects

Work on **copies**. Vivado rewrites `.xpr` in place on upgrade and there is no undo.

```bash
mkdir -p ~/zybo-revival && cd ~/zybo-revival
cp -r "/mnt/HDDRStorage/Deep Storage/old stuff/Windows/project_4" .
```

Suggested order, easiest first:

1. **`bram_test`** — trivial 2018.3 PS7+BRAM design. Pure smoke test: does 2025.2 upgrade a 7-year-old
   block design and re-generate a bitstream? If this fails, everything else will too.
2. **`project_4`** — 2019.2, has a prebuilt `.xsa` and `.bit`. Even if the *build* misbehaves, you can
   program `design_1_wrapper.bit` straight from Hardware Manager and confirm the board is alive.
3. **`ScrubberV2.0`** from Drive — the real target.

What to expect on open:

- *"Project is from an older version, upgrade?"* → yes (on your copy).
- IP status window will list every IP as locked. **Reports → Report IP Status → Upgrade Selected**.
  PS7, AXI BRAM Controller, BRAM Generator, AXI SmartConnect and Proc Sys Reset all upgrade cleanly
  across this range in practice.
- The board part will be unresolved until you've done §5. Fix via *Settings → General → Project device*.
- `ICAPE2` and `FRAME_ECCE2` are 7-series primitives and are still in the 2025.2 libraries — no change
  needed. (`sim_Frame_ecc` on Drive is presumably a behavioural model for simulation.)

**If it fails**, the usual culprits are a locked block design that won't re-validate, or an IP with a
dropped parameter. Rather than fighting it: regenerate the block design from the Tcl. Every Vivado
project stores one at `<proj>.srcs/sources_1/bd/design_1/design_1.bd`, and you can export a clean
script from a working session with `write_bd_tcl`.

### Fallback: Vivado 2019.2

Only if 2025.2 genuinely can't rebuild the design.

- Download from the AMD archive; needs an AMD account.
- Requires a **WebPACK licence** (free, generate at <https://www.xilinx.com/getlicense>) — the 2019
  `.lic` files on your HDD are node-locked to a dead MAC and won't help.
- Extra deps: `libtinfo.so.5` (Arch: `ncurses5-compat-libs` from AUR; Fedora:
  `ncurses-compat-libs`). On very new glibc you may also need
  `export LD_PRELOAD=/usr/lib/libudev.so.1` for the Hardware Manager.
- 2019.2 is the **last release with the classic SDK**, so the
  `workspace/` apps (`fault_injection`, `address_ctrl`, `tt`) open natively. In Vitis Unified 2025.2
  you'd have to recreate those as new platform/application projects from the `.xsa`.

Realistically the pragmatic split is: **hardware in 2025.2, and if the SDK apps prove painful, keep a
2019.2 install alongside just for them.** They coexist fine in separate directories.

---

## 7. Suggested order of operations

1. Download the 2025.2 Linux installer **today**, before the free-tier download situation changes.
2. Install prerequisites, install Vivado+Vitis, run `install_drivers`, add board files.
3. Unpack the two `.rar` archives on the HDD (`unrar x` / `7z x`) so you can see what's in them.
4. Pull `ScrubberV2.0` and the `1zA5V…` module tree down from Drive to
   `/mnt/HDDRStorage/backup/project/rtl/`.
5. Smoke-test with `bram_test`, then program `project_4/design_1_wrapper.bit` to confirm the board and
   cable work.
6. Open `ScrubberV2.0`, upgrade IP, synthesize.
7. Read `FPGA_Scrubber_Full_Report.docx` and `InternalScrubberSpecs_v10b.docx` (both already in
   `Windows/Downloads/`) to reload the architecture into your head.
8. Consider `git init` over the whole RTL set before you change anything.

---

## Sources

- [AMD Vivado Licensing Options](https://www.amd.com/en/products/software/adaptive-socs-and-fpgas/vivado/vivado-licensing-options.html)
- [Adaptive SoCs & FPGA Design Tools Downloads – 2025.2](https://www.amd.com/en/support/downloads/adaptive-socs-and-fpgas/development-tools/2025-2.html)
- [Tom's Hardware — AMD leaves Linux FPGA users in the lurch with Vivado licensing update](https://www.tomshardware.com/software/linux/amd-leaves-linux-fpga-users-in-the-lurch-with-controversial-vivado-licensing-update-new-tier-model-restricts-future-free-versions-to-windows)
- [Digilent Forum — Licensing changes to Vivado/Vitis from 2026.1 onwards](https://forum.digilent.com/topic/33916-licensing-changes-to-vivadovitis-from-20261-onwards/)
- [itsfoss — AMD Pulls a Bait-and-Switch on Linux Users with Vivado Licensing Changes](https://itsfoss.com/news/amd-vivado-bait-and-switch-on-linux-users/)
- [Installing Xilinx Vivado on Ubuntu 22.04 / 24.04 — T.K. Lab Notes](https://tk233.gitbook.io/notes/risc-v-soc/vivado-stuff/installing-xilinx-vivado-on-ubuntu-22.04-24.04)
- [AMD FPGA Tools 2025.1/2025.2 Install on Ubuntu 24.04 — Hackster](https://www.hackster.io/whitney-knitter/amd-fpga-tools-2025-1-2025-2-install-on-ubuntu-24-04-4f5b60)
- [Digilent vivado-boards repository](https://github.com/Digilent/vivado-boards)
- [Digilent Adept 2 Runtime](https://digilent.com/reference/software/adept/start)
- [Zynq-7000 SoC Embedded Design Tutorial (UG1165)](https://docs.amd.com/r/en-US/ug1165-zynq-embedded-design-tutorial/Zynq-7000-SoC-Embedded-Design-Tutorial-UG1165)
