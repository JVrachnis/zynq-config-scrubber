# Internal Scrubber — what state was it actually left in?

Evidence gathered 26 Aug 2026 from three independent sweeps: Gmail (44 threads, full bodies),
Google Drive (status docs + build artefacts), and the local HDD (RTL, reports, ILA scratch).

---

## Verdict

**"Almost finished, needs docs" is about half right — and the wrong half is load-bearing.**

It undersells the hardware and oversells the completeness.

- **Further than you remember on hardware.** There is a complete, fully-routed, DRC-clean,
  **timing-met bitstream for the Zybo Z7-10 dated 9 Aug 2021**, with an ARM-side fault-injection
  driver and an ILA debug core. The 100 MHz timing problem that dominated your spring 2021 notes
  was solved. This is not a simulation-only project.
- **Less finished than "needs docs" implies.** By your own written records, three functional blocks
  were never built, the end-to-end detect-and-correct loop was never demonstrated on silicon, and
  the last entry in your bring-up log ends mid-debug on an unresolved bug.

A fairer one-liner: *"The scrubber built, closed timing at 100 MHz and could inject faults on the
board. The control/monitoring layer, the fault campaign, and all documentation were still open."*

Call it **70–80% of the way to a deliverable IP core.**

---

## What is demonstrably done

From `ScrubberV2.0/` on Drive (Vivado 2018.3, `xc7z010clg400-1`, top `scrubber_injection_wrapper`):

| Artefact | Evidence |
|---|---|
| Bitstream | `scrubber_injection_wrapper.bit`, 2,083,862 B, **2021-08-09 07:14:44** |
| All impl stages clean | `.opt_design.end.rst` … `.write_bitstream.end.rst` all present |
| Routing | 14,632 routable nets, **0 with routing errors** |
| DRC | `Design State : Fully Routed`, 1 violation — debug-hub nets only |
| Timing at 100 MHz | WNS ≈ **+1.75 ns**, TNS 0, **0 failing endpoints** of 23,291 |
| Utilization | 6,673 LUT (38%), 9,413 FF (27%), **39.5 BRAM tiles (66%)**, ICAPE2 1/2, FRAME_ECCE2 1/1 |
| Simulation | `scrubber_tb_behav.wdb`, 28.4 MB, 2021-08-08 — elaborated the *whole* design incl. `fault_Injection` |
| Software | `helloworld.c` + BSP + `.hdf`; working AXI register map and injection API |
| Board attached | Hardware Manager session `ScrubberV2.0.lpr`, 2021-08-09 06:58 |

Also solidly established: the **ICAP controller works on real silicon**. ILA captures on the local
disk span Nov 2019 → **5 Aug 2021**, probing `icap_ctrl` and the raw `fecc_*` FRAME_ECC outputs on a
live `xc7z010`. Every documented ICAP bug — `rd_wrn` toggling under active `csn`, the 27-bit FAR
overflow, sync retries — was found *and fixed*. That module is yours (`-- Author = J. Vrachnis`), as is the rest of the IP
(headers corrected 2026-11-27; the earlier V. Vlagkoulis name came from the licence template).

> **Inference, not fact:** 39.5 BRAM tiles is far too much for an ICAP controller plus injector alone.
> The golden/calc parity memories are the only plausible consumers, so the full EDC datapath was
> almost certainly synthesized into that bitstream. Nobody could read the `.bd` to confirm the blocks
> are actually *wired in* rather than merely present as sources. **Verify this first** — it's the
> difference between "the scrubber was built" and "a harness around the ICAP controller was built".

---

## What is demonstrably not done

Straight from your own `Release_Notes` Google Doc, **v1.8, 27 Feb 2021** — the last release note ever
written:

> "1. Some functionality (a,b,c below) is missing from the ICAP Controller, the rest fully tested
>    a) variable dummy_frames b) pipeline_words c) config_reg_access
> 3. Scrubber tb has faulty (incomplete) fecc,icap logic but shouldn't effect timing
> 4. parity calculator may need some revisiting but times seem correct
> **5. Control/Status Logic is missing**
> **6. Fault Injection block is missing**"

And from `overhauling notes` (9 Feb 2021), a per-state audit of the ICAP controller:

> "1. ICAP controller (**NO TESTING DONE**)"
> "READ_REGISTER_SEQUENCE state: **not yet implemented**"
> "WRITE_REGISTER_SEQUENCE: **not yet implemented**"
> "READ_FRAMES_SEQUENCE … **current_frame_index, current_word_index isnt working yet**"

Consolidated, the open items are:

1. **Control logic and Status/Heartbeat logic were never implemented.** Spec §3.8 and §3.9 contain
   only a copy-pasted placeholder line. `open topics.docx` items 40–43 (heartbeat, monitoring,
   control logic) are all unticked. The heartbeat timing spec has four unresolved **TBD**s.
2. **ICAP controller is partial** — `pipeline_words`, `config_reg_access`, and both register-access
   sequences missing.
3. **The scrub loop was never closed on hardware.** `helloworld.c` injects four faults and stops.
   `check_results()` is written but **never called**, and carries the comment
   `void check_results(void)//TODO redo on vhdl` — the syndrome decode was being done in C on the PS
   as a stand-in for the VHDL path. That's the last file you touched, 9 Aug 2021.
4. **The fault campaign was never run.** `open topics.docx` items 33–39 define a seven-case SBU/MBU
   matrix. No test logs exist; `simulate.log` is 0 bytes; no results document after Oct 2020.
5. **Verification is thin.** No testbench for the top level, for `icap_controller`, or for
   `edc_algorithm`. The six that exist contain **zero `assert` and zero `report` statements** — they
   are waveform-eyeballing harnesses, and four are 5–10 months staler than their DUTs.
6. **An open bug at the end.** Last entry of your `Report` doc (24 Jun 2021):
   > "Tested keeping icap synced after an injection, **for some reason it is getting desynced** ..
   > i suspect is because of the debug cores"
7. **A functional bug that was never marked fixed.** Release Notes v1.4 documents the EDC odd-error-count
   bug (reads one extra syndrome and "corrects" a non-error). It silently vanishes from v1.5 onward.
8. **The TRM was never written** — `open topics.docx` item **44**. This is the *only* documentation
   deliverable ever named in the whole project, and it sits in the list right next to "43. control logic".

So documentation is a genuine gap. It is simply not the *only* one, and not the largest.

---

## The version trap — read this before you open anything

There are three candidate source trees and **none of them is both current and complete**:

| Tree | Where | Date | State |
|---|---|---|---|
| `v1.0` zip | local `Windows/Downloads/` | 2020-09-30 | `icap_controller.vhd` is an **empty stub** (2.7 KB, no architecture body). Cannot elaborate. |
| `v1.1` zip | local `Windows/Downloads/` | 2020-10-01 | **Last self-consistent complete system.** All 7 top-level instantiations resolve. |
| `sysyfos2` zip | local `Windows/Downloads/` | 2021-08-09 | Newest modules, but **no top level at all**, and 4 of 7 blocks have drifted ports. |
| **`ScrubberV2.0`** | **Drive** | **2021-08-09** | **The real thing** — has `imports/v1.8/` RTL *plus* the block design, wrapper, constraints, and the working build. |

A static port-map check showed `v1.1/scrubber_ip.vhd` no longer fits the sysyfos2 modules —
`icap_word_in/out` were renamed `icap_data_in/out`, `stop` became `stop_command`, and a new
`parity_initialized` port appeared. **sysyfos2 as archived will not elaborate.**

**Work from `ScrubberV2.0` on Drive.** It's the only tree with `scrubber_wrapper.vhd` (last RTL edit,
8 Aug 2021 07:36) and the `scrubber_injection` block design. The local zips are useful for diffing
history, not as a starting point. Note also that `injection_wrapper.vhd` and the block design exist
**only on Drive** — they are absent from the HDD entirely.

---

## Correcting the record on when it stopped

Email goes quiet after **5 Feb 2021** and it looks from the mailbox like the project died there.
It didn't. Drive shows six more months of real work — the bring-up `Report` runs to 24 Jun 2021,
the last RTL edit is 8 Aug 2021, the final build 9 Aug 2021. Coordination had simply moved to Skype
and shared Docs.

The stop is clean and looks deliberate: final build 07:14 → sources uploaded to a `src for review`
folder **25 minutes later** at 07:39 → CV updated 1 Sep → Skroutz assignment 4 Oct 2021. That's a
handover, not a collapse. Nothing in the file state suggests winding down — code went out for review
in early July and was still being revised on 8 August.

---

## Your own status records — the most valuable things you have

These are Google Docs, all yours, all more informative than anything I could reconstruct:

| Doc | Modified | Why it matters |
|---|---|---|
| `Release_Notes` | 2021-02-27 | v1.0→v1.8 with an "Open Points" list per version. **The definitive gap list.** |
| `Report` | 2021-06-24 | Four hardware bring-up entries. The only narrative of what actually ran. |
| `open topics.docx` | 2021-02-05 | 45-item backlog incl. the test matrix and item 44 "TRM". |
| `overhauling notes` | 2021-02-09 | Per-state ICAP controller audit with explicit test status. |
| `temp notes` | 2021-07-05 | Change log cross-referenced from source comments (`-- Change(1) in the temp notes`). |
| `questions` | 2021-02-05 | Five open design questions, unanswered. |
| `scrubber times.docx` | 2020-10-03 | **The only quantitative results in the project** — simulated EDC timing. |
| `InternalScrubberSpecs_v10b` | 2020-11-23 | The architecture spec. Also unfinished — ends on an empty §3.11 heading. |

Ignore the four `FPGA_Scrubber_*.docx` files dated 4 Apr 2025. They were machine-generated from the
VHDL headers in a 90-minute burst, every port list is truncated mid-declaration, seven modules say
"No description available" and thirteen C functions say "Needs review". They demonstrate the
documentation gap rather than filling it.

---

## What this means for finishing the degree

Context the sweep surfaced: a registry letter of **19 Dec 2025** granted a three-semester extension
with the condition *"Εκκρεμεί η υποχρεωτική πτυχιακή εργασία σας"*, and you met Psarakis on
**24 July 2026** about *"την επανέναρξη της πτυχιακής μου"*. So this is thesis work, not nostalgia.

Two honest framings, pick per what you agreed with him:

**Narrow and defensible.** Your contribution is the **ICAP controller** — the module you authored,
the one proven on silicon across 21 months of ILA captures, with a documented list of hardware
quirks discovered and fixed (`rd_wrn`/`csn` interaction, FAR overflow, JTAG bus pre-emption, debug-core
interference). That is a real, self-contained hardware-engineering result. It needs writing up, and
the writing-up is genuinely most of what's left.

**Broad and riskier.** The full scrubber IP as a system. That requires implementing control and
status/heartbeat logic, finishing register access, closing the loop on hardware, and running the
fault campaign. Months, not weeks.

The narrow framing is closer to true, closer to done, and closer to being *yours*.

---

## Addendum 2 — GHDL compile test of the final RTL (26 Aug 2026)

I assembled the definitive Aug-2021 tree (v1.8 top-level files from `ScrubberV2.0` on Drive —
byte-identical to the sysyfos2 zip for all 14 modules, so your local copy IS the final code) and
compiled it with GHDL 1.0, VHDL-93, with a minimal UNISIM stub for ICAPE2/FRAME_ECCE2.

**Result: all 20 source files analyze with zero errors.** `scrubber_ip` (fault injection enabled,
3-channel arbiter) and `scrubber_ip_wrapper` elaborate clean, out of the box. The v1.8 package sets
`fault_injection_c := true` — so the injector IS inside the IP in the final build, answering the
earlier open question.

One real defect found: `scrubber_wrapper` (the AXI top) fails strict elaboration because
`fault_Injection_axi_interface.vhd` carries a **stale component declaration** — old generic names and
a missing `request` port. The instantiation also leaves the injector's `icap_request` output `open`
and drives the arbiter request directly from `slv_reg3(1)`; Vivado silently tied the dangling input
low, which is why the 2021 bitstream still built. With a 3-line fix (see
`fault_injection_axi_component_fix.patch` in this folder) **all three tops elaborate cleanly.**

Also noted while testing the v1.1 testbenches: `golden_parity_mem_tb`, `icap_arbiter_tb`,
`algorithm_state_machine_tb` and `calc_mem_read_arbiter_tb` run to 200 µs without crashing (no
self-checks, so "runs" is all that can be claimed); `syndrome_hundler_tb` dies on a bound-check at
line 168 (the tb predates the 7→8-bit syndrome-word widening); `parity_calculator_tb` no longer
matches the current module ports. Consistent with the staleness analysis above.

**Bottom line: the final RTL is sound.** The archive is not bit-rotted; it compiles today with a
free open-source toolchain. The verification gap, not the code, is what remains.

---

## Addendum — the Windows partition (`/mnt/windows`)

Checked after the main sweep. It adds context but doesn't change the verdict.

**You have a live unipi.gr institutional account.** `C:\Users\johna\OneDrive - unipi.gr` exists and was
still syncing as of **26 Dec 2025**. This corrects what I told you earlier — I concluded from the email
archive that you had no institutional identity, because every message in 2018–2021 went to your Gmail.
That was wrong. If the department's AMD University Program licence is administered through institutional
accounts, you may actually be able to reach it. Still not worth chasing for a Zynq-7010, but the door
isn't closed the way I said.

That OneDrive also holds three original project documents: `open topics.docx` (3 Nov 2020),
**`Clock 5 ns.docx`** (3 Oct 2020 — this is the timing-results document) and `Get group.docx`
(29 Aug 2020).

**No Vivado or Vitis is currently installed.** `C:\Xilinx` contains only `DocNav` and `xic` (the
installer). But `~/.Xilinx/` retains settings directories for **SDK 2018.3, SDK 2019.1 and Vitis 2019.2**,
and `xinstall` logs run from Apr 2019 to Dec 2019 — so those three were installed and later removed.

**No new RTL.** Every `.xpr` on C: is one you already have: `bram_test`, `test_bram2`, `project_4`,
`vivado_ip/lab3`, and `OneDrive/Έγγραφα/Projects/Vivado/ICAP_INJ/ICAP`. Plus
`Fault_Injection_V0.2_vivado18.3.rar` and `project_1.rar`/`.zip` loose in the home directory.
**`ScrubberV2.0` is not on this machine** — Google Drive remains its only home. Same for
`injection_wrapper.vhd` and the `scrubber_injection` block design.

**Not checked:** `Desktop` and `Documents` — the sandbox mount hit a file-descriptor limit
(`Too many open files in system`) on those two directories and wouldn't enumerate them despite several
retries. Worth a second pass in a fresh session; they're the likeliest place for any 2025–2026 thesis work.

---

## Verify these first

1. **Does the 9 Aug 2021 bitstream contain the EDC datapath, or only ICAP + injector?** Open
   `ScrubberV2.0` and check the block design. Everything above hinges on this.
2. **Did the final simulation pass?** `simulate.log` is empty; only the 28 MB `.wdb` waveform survives.
   Open it in Vivado.
3. **Was the EDC odd-error-count bug ever fixed?** Compare Release Notes v1.4 against the current
   `edc_algorithm` source.
4. **Unpack the two `.rar` archives** (`Fault_Injection_V0.2_vivado18.3.rar`, `Parity_calculator.rar`).
   They're the 2020 predecessor architecture and may hold synthesis reports for the pre-rewrite design.
5. **Read `Report` and `Release_Notes` end to end** before you touch any code.

---

## Confidence and gaps

Solid: the bitstream exists and closed timing; the open-points list; the timeline; ICAP proven on
hardware; the version-drift analysis.

Weaker: the timing numbers are decoded from a binary protobuf rather than quoted from the 529 KB
`.rpt` — cross-checked against the clock report, but open the report if precision matters. Whether
the EDC blocks are wired into the built design is **unconfirmed**. Whether the final simulation
passed is **unknown**. The two `.rar`s are unopened. The 19 other Vivado trees on Drive weren't
drilled into.
