# Research audit — internal 2-D configuration scrubber thesis

Date: 23/11/2026. Role: external examiner. Read-only on the repository; the only file written is this one.
Analysis scripts ran from a scratch directory outside the repo and are reproduced in Appendix A.

Evidence tags used throughout:

* **[V]** verified by me today (re-read in the source, recomputed from the data files, or decoded from a capture).
* **[R]** reported in the repo's own documents; not re-verified.
* **[I]** inferred from verified facts; the reasoning is given.
* **[J]** examiner's judgement.

Thesis locations are `T:L<n>` = `docs/scrubber_thesis.tex` line n (working-tree version of 23/11/2026).
`F:§n` = `campaign/2026-09-01_validation/FINDINGS.md`. `A:§n` = `campaign/2026-11-23_offline/ANALYSIS.md`.
`H:§n` = `fpgaMaster-hitstorm/HITSTORM_NOTES.md`.

What was read: the English thesis in full (all chapters, appendices, bibliography; the schematic/interface
reference chapter T:L1116–1405 was skimmed), TRM sections on validation, limits and matrix, the defence
deck's results and conclusion frames, FINDINGS §3–4 and §13–19, `coverage.py`, ANALYSIS.md, HITSTORM_NOTES.md,
and the `2026-11-23_ila` logs. The ILA directory has no written report; I decoded
`20_hunt_noguard_events_i1.csv` with `vivado/ila14_events.py` myself (§2.6). The beam databases
(`~/Unipi/fpgaCern/temp/{CERN2018,GSI2019}/*_UPSETS.csv`) were re-analysed with stdlib Python (Appendix A).

---

## 1. The five most damaging holes (summary)

1. **The scrubber can mis-correct, and the thesis says it cannot.** A capture from today shows a
   parity-based correction importing another frame's error into the frame being repaired, followed by a
   writing livelock with 43,615 completed "corrections" [V, §2.6]. The thesis states "nothing is written,
   so there is no mis-correction" (T:L2043–2044), the defence deck repeats it (slide "Capacity…", `scrubber_defense.tex`
   L459), FINDINGS §4 says the mixed code "never does this", and `coverage.py` has no mis-correction
   outcome for the mixed code. The only bit-exact check ever run (`exact` flag, T:L2212–2216) covered
   single-bit vectors.
2. **The headline coverage (99.80 % / 100 %) does not survive inspection of its own inputs.** The number is
   reproducible [V], but: its denominator is upset *frames*, 96.7 % of which are single-bit frames any
   ECC-only scrubber fixes; 38.6 % of the "CLB upsets" are masked dynamic bits (flip-flop/LUT-RAM state),
   not configuration cells; 93 frames (23 on static bits) that the model counts as corrected have a zero
   Frame-ECC syndrome and are invisible to this scrubber's detector; and the GSI set comes from a
   different, larger device than the thesis states [V, §2.4–2.5].
3. **No baseline.** There is no comparison with Xilinx SEM IP, which on the same part offers ECC repair,
   *enhanced repair of two-bit adjacent errors* (the thesis's "key finding" MBU class), replace from golden
   data, essential-bit classification and error injection, in 509–863 LUTs against this design's 3289–4005 [V
   for the SEM figures, PG036]. On the CERN static data the 2-D code's increment over ECC-only repair is
   3.2 % of particle events; over SEM enhanced repair roughly 1.1 % of upset frames; on the GSI data it is
   2 events in 5,825 [V, §2.3].
4. **No reliability argument, and the measured self-failure rate is contaminated.** No FIT/MTBF/availability
   estimate, no cross-section of the scrubber itself. The self-upset "4–12 % fatal" figures the conclusions
   stand on (T:L2305–2308, L2404–2406) were measured with target lists shifted by one frame, and the test
   list belonged to a different bitstream [R, A:§0, §6]. A first-order estimate suggests the scrubber's own
   fatal cross-section is of the same order as the events it uniquely corrects (§2.7) [I].
5. **The novelty claim is not stated, and the nearest prior work is missing or under-described.** The 2-D
   scheme was published by the group (RADECS 2019, SEFUW 2020) and — not cited — in IEEE TNS 2022
   (doi:10.1109/TNS.2022.3151977), where it is reported as beam-validated. The thesis's real contribution is
   the on-chip implementation and its verification; the contribution list (T:L190–200) does not say that,
   and item 5 still claims a "diagnosis of the fault injector's ICAP/ECC limitation" that the thesis itself
   retracts at T:L1551–1565 [V].

Also serious, below the top five: single device, single placement per configuration, no beam test of this
implementation; no threats-to-validity section; three factual statements about the night run that
ANALYSIS.md has since overturned are still in the thesis text (§2.11).

---

## 2. Research holes

### 2.1 Problem framing and contribution statement

**What the thesis claims.** Five contributions (T:L195–199): the beam-data pipeline and the adjacency
finding; recovery/modernisation of the VHDL; completion of the continuous-scan loop; an observability and
injection methodology; hardware demonstration plus a "diagnosis of the fault injector's ICAP/ECC limitation".
The abstract (T:L101–121) and conclusions (T:L2346–2409) add the hardening work and the measurement audit.

**Problems.**

* **No sentence says what is new relative to the state of the art** [V]. The related-work section is 26 lines
  (T:L223–248). SEM IP gets one sentence (T:L224–225) with no citation key (`\cite{sem}` occurs 0 times;
  the PG036 entry sits unused in the bibliography) [V]. The reader is never told that the code itself is
  prior published work of the group and that this thesis implements it on-chip.
* **The provenance is recoverable from the SEFUW 2020 abstract and it constrains the claim** [V, fetched
  today]: the published scheme was an *external* scrubber on a second Zybo driving JTAG, with "only the
  parity bits … stored in a rad-hard memory", and it reported "100 % error correction coverage of the single
  and multiple upsets observed" at CERN 2018; the on-chip version is announced there as future work. So the
  defensible novelty is: *first internal (ICAPE2 + FRAME_ECCE2) implementation of the group's mixed 2-D
  code, with the continuous scan, a parameterised (S, G) geometry, self-protection, and a silicon
  fault-injection characterisation.* Say exactly that.
* **A regression against the published scheme is not discussed** [I]: moving the golden parity from an
  external rad-hard memory into on-chip BRAM puts the reference inside the radiation environment. The byte
  parity (T:L1745–1755) detects, it does not correct, and its silicon test was not possible (T:L2147). An
  examiner will ask why the internal variant is better than the published external one on anything but
  latency.
* **Contribution 5 is retracted by the thesis itself** [V]. T:L199 claims a "diagnosis of the fault
  injector's ICAP/ECC limitation"; T:L1551–1565 says that diagnosis "was wrong". The same stale claim
  survives in the Methodology chapter (T:L1483–1488: "what it actually plants is a fixed, correctable error
  at the target frame regardless of the word/mask parameters"), in Table `tab:specvsbuilt` (T:L996: "ECC
  limit found") and in Appendix D (T:L2507: "the (ECC-limited) on-chip injector"). Four places contradict
  the Results chapter.
* **Contribution 1 over-reads the data** (details in §2.4): the adjacency "key finding" holds for CERN 2018
  only; in GSI 2019, 2 of 103 two-bit frames are adjacent pairs [V].
* **Two thirds of the document is engineering narrative** (project history, bug hunts, measurement
  retractions). That is legitimate and well written, but a committee will ask for the research question,
  the hypothesis and the result in one paragraph each. They are not there. [J]

**What is defensible and under-sold** [J]: (i) the on-chip realisation and its ICAPE2 timing facts
(T:L924–974); (ii) the closed-loop bench calibrated against ILA data; (iii) the self-upset campaign on the
scrubber's own essential bits with a supervisor — rare in the literature at this level of honesty;
(iv) the measured livelock/capacity behaviour and mark-and-skip; (v) a new observation hiding in the data
that the thesis does not report (§2.4, item 6): adjacent-frame upset pairs occur only between minors
(2k, 2k+1), which is direct physical evidence that S = 2 with subgroup = minor mod 2 is the matched interleave.

### 2.2 Related work: what is cited, missed, mis-characterised

All entries below exist; the URL or DOI is the one I resolved today. Where I verified only title-level
existence, it says so. Descriptions marked † are from my prior knowledge of the paper and were not re-read today.

| # | Work | What it does | Status in thesis |
|---|---|---|---|
| 1 | Vlagkoulis et al., "Configuration Memory Scrubbing of SRAM-Based FPGAs Using a Mixed 2-D Coding Technique", IEEE TNS 69(4), 2022. doi:10.1109/TNS.2022.3151977 | Journal version of the scheme this thesis implements; abstract reports validation under heavy ions, "corrected all the single and multiple upsets observed". | **Missed.** The most important omission: it is the direct antecedent and it already claims beam validation. |
| 2 | Vlagkoulis et al., RADECS 2019, doi:10.1109/RADECS47380.2019.9745693 | First publication of the mixed 2-D code. | Cited (T:L226–231). DOI as given in the thesis, not re-resolved. |
| 3 | Vlagkoulis, Psarakis et al., SEFUW 2020. https://indico.esa.int/event/328/contributions/5383/ | External JTAG scrubber on a Zybo; parity in rad-hard memory; internal version announced. | Cited (T:L248), but the external/internal distinction is not drawn. |
| 4 | AMD/Xilinx PG036, Soft Error Mitigation Controller v4.1. https://docs.amd.com/r/en-US/pg036_sem | Internal scrubber IP on ICAPE2 + FRAME_ECCE2: repair (1-bit, ECC), **enhanced repair (1-bit and 2-bit adjacent, ECC + per-frame CRC in BRAM)**, replace (any multiplicity, golden frames from SPI flash), essential-bit classification, error injection, status/monitor/fetch interfaces. Zynq-7000: 509 LUT / 361 FF / 3 RAMB18 minimal; XC7Z010 all options 863 LUT / 681 FF / 3 RAMB18 + 2 RAMB36; estimated controller FIT ≈ 7 (upper bound); typical detection latency 25 ms. | **Mis-characterised by omission** (T:L224–225: "a reference internal scrubbing solution built on the same primitives"). In the bibliography but never cited. |
| 5 | Stoddard, Gruwell, Zabriskie, Wirthlin, "High-speed PCAP configuration scrubbing on Zynq-7000", FPL 2016. doi:10.1109/FPL.2016.7577301 | PS-side scrubbing through PCAP. | Cited (T:L225–226). |
| 6 | Stoddard, Gruwell, Zabriskie, Wirthlin, "A Hybrid Approach to FPGA Configuration Scrubbing", IEEE TNS 64(1), 2017. doi:10.1109/TNS.2016.2636666 | 7-series hybrid: fast internal readback-CRC/ECC path for the common case, external scrubber for what it cannot repair. Same division of labour as "internal 2-D + supervisor". | **Missed.** |
| 7 | Wirthlin, Lee, Swift, Quinn, "A Method and Case Study on Identifying Physically Adjacent Multiple-Cell Upsets Using 28-nm, Interleaved and SECDED-Protected Arrays", IEEE TNS 61(6), 2014. doi:10.1109/TNS.2014.2366913 | Statistical recovery of physical adjacency in 28 nm 7-series configuration memory, whose frames are interleaved so that MCUs are spread across SECDED words. | **Missed.** It is the prior art for the thesis's Chapters 5–7 (pattern mining on the same technology). |
| 8 | Lee, Swift, Wirthlin, "Addressing Angular Single-Event Effects in the Estimation of On-Orbit Error Rates", IEEE TNS 2015. Preprint: https://www.osti.gov/servlets/purl/1262954 | Kintex-7 325T heavy ions; converts bit upsets to *events* before rate prediction; readback every 10 s at low flux to keep coincident SBUs from mimicking MCUs; strong tilt/rotation dependence of MCU size along columns. | **Missed.** Directly relevant to the frame-vs-event and coincidence-window issues of §2.5. |
| 9 | Lee, Wirthlin, Swift, Le, "Single-Event Characterization of the 28 nm Xilinx Kintex-7 FPGA under Heavy Ion Irradiation", REDW 2014. https://www.sandia.gov/research/publications/details/single-event-characterization-of-the-28-nm-xilinx-kintex-7-field-programmab-2014-01-07/ | Heavy-ion CRAM/BRAM cross-sections for the same 28 nm process. | **Missed.** Needed for any rate estimate. |
| 10 | Tambara et al., "Heavy Ions Induced Single Event Upsets Testing of the 28 nm Xilinx Zynq-7000 All Programmable SoC", REDW 2015. https://repositorio.fei.edu.br/handle/FEI/3944 | Independent heavy-ion CRAM data on the Zynq-7000 itself. | **Missed.** |
| 11 | Quinn, Graham, Krone, Caffrey, Rezgui, "Radiation-Induced Multi-Bit Upsets in SRAM-Based FPGAs", IEEE TNS 52, 2005. https://ui.adsabs.harvard.edu/abs/2005ITNS...52.2455Q/abstract | The standard MBU reference for Xilinx configuration memory; MBUs defeating TMR. | **Missed.** |
| 12 | Park, Lee, Roy, "Soft-Error-Resilient FPGAs Using Built-In 2-D Hamming Product Code", IEEE TVLSI 20(2), 2012. doi:10.1109/TVLSI.2010.2095435 | A 2-D product code over configuration memory for multi-bit correction†. The obvious "2-D code for FPGA configuration" precedent. | **Missed.** |
| 13 | Rao, Ebrahimi, Seyyedi, Tahoori, DAC 2014 (doi:10.1145/2593069.2593191) and Ebrahimi et al., IEEE TVLSI 2016 (doi:10.1109/TVLSI.2015.2416074) | Frame-level ECC used to *locate* the bad frame, an erasure/parity code across frames to *reconstruct* it† — conceptually the closest scheme to this one. | Cited in one clause (T:L245–246: "likewise exploit a second parity dimension"). **Under-described**: the thesis must say how its scheme differs (built-in FRAME_ECC, interleave matched to measured adjacency, on-chip golden parity, measured on silicon). DOIs as given in the thesis. |
| 14 | Tonfat, Kastensmidt, Rech, Reis, Quinn, "Analyzing the Effectiveness of a Frame-Level Redundancy Scrubbing Technique for SRAM-based FPGAs", IEEE TNS 62(6), 2015. doi:10.1109/TNS.2015.2489601 (https://www.osti.gov/biblio/1334144) | Internal scrubber with no golden copy: repairs from redundant frames; neutron test + fault injection on Virtex-5; reports area/energy against other scrubbers. | **Missed.** A golden-copy-free internal scrubber with a beam test is exactly the comparison class. |
| 15 | Heiner, Collins, Wirthlin, "Fault Tolerant ICAP Controller for High-Reliable Internal Scrubbing" (BYU; NASA MAFA 2007 slides: https://nepp.nasa.gov/MAFA/talks/MAFA07_19_Heiner.pdf; the IEEE Aerospace 2008 paper exists under the same title, DOI not resolved today) | TMR-hardened internal ICAP scrubber; treats upsets inside the scrubber as the limiting factor. | **Missed.** The prior art for Chapter "Self-Hardening the Scrubber". |
| 16 | Berg et al., IEEE TNS 2008, doi:10.1109/TNS.2008.2001422; Herrera-Alzu & López-Vallejo, IEEE TNS 2013, doi:10.1109/TNS.2012.2231881; Heiner et al., FPL 2009, doi:10.1109/FPL.2009.5272543 | Internal vs external scrubbing; scrubber design space; scrubbing via PR. | Cited (T:L240–243), each in half a sentence, with no result quoted. Berg's internal-versus-external result† should be confronted with the 4–18 % figure of this work. |
| 17 | Giordano et al., "Redundant-Configuration Scrubbing of SRAM-Based FPGAs", IEEE TNS 2017 (catalogue record: https://bvbvf1.bib-bvb.de/vufind/PrimoRecord/cdi_ieee_primary_7990155) | Scrubbing from redundant configuration; title-level verification only. | Missed. |
| 18 | AMD/Xilinx UG116 Device Reliability Report, SEU chapter. https://docs.amd.com/r/en-US/ug116/SEU-and-Soft-Error-Rate-Measurements | Per-family CRAM/BRAM soft-error rates (FIT/Mb, neutron cross-sections); typical device vulnerability factor 5 %, worst case 10 %. | **Missed**; needed for §2.7. |
| 19 | Group thesis, University of Piraeus, "Commercial off-the-shelf programmable System-on-Chip devices for space applications" (https://dione.lib.unipi.gr/xmlui/handle/unipi/19605) and the SEFUW 2023 Zynq-7000 error-rate talk (https://indico.esa.int/event/439/contributions/7941) | The group's own SEE characterisation and error-rate study on CERN/GSI/PSI data; title/abstract-level verification only. | Missed; likely the cheapest source for the rate inputs of §2.7. |

Not included because I could not confirm details today: any Xilinx XAPP on SEM integration for Zynq-7000,
and SEC-DAEC code papers (Dutta & Touba) that an examiner may raise as "why not double-adjacent-correcting
ECC" — the answer is that the built-in ECC cannot be changed, but the alternative deserves a sentence.

### 2.3 Baseline: there is none

**Fact** [V]: the thesis contains no measurement of any other scrubber, on this board or any other, and no
table comparing against published numbers. `coverage.py` models an "ecc" configuration it labels "SEM-like
single-bit correction" (repair mode only); SEM's enhanced-repair and replace modes are not modelled.

**Why this is damaging.** The comparison a committee can do in its head from public numbers [V for inputs]:

| | SEM IP v4.1 on Zynq-7000 (PG036) | This design (thesis) |
|---|---|---|
| LUT / FF | 509 / 361 minimal; 863 / 681 on XC7Z010 with all options | 3289 / 3114 (S2G64), 4005 / 3339 (S4G64) as reported in the matrix table (T:L2068–2071, F:§15.1); whether that is the core or the whole block design is not stated |
| Block RAM | 3 RAMB18 (+2 RAMB36 for enhanced repair/classification on XC7Z010) | 20 BRAM tiles (S=2), 37 (S=4) of the part's 60 |
| Corrects | repair: 1 bit/frame; enhanced repair: + 2-bit adjacent; replace: anything (needs SPI flash) | 1 bit/frame; any multiplicity if it is the only multi-bit frame of its subgroup *and* detected |
| Detection | built-in readback CRC + ECC, ~25 ms typical | custom ICAP readback + ECC flags only, 5–6 ms measured (T:L1965–1966) |
| Classification / injection / status | essential bits; injection; UART/SPI monitor | none / test-only injector / diagnostic AXI words |
| Own failure rate | ≈ 7 FIT estimated, upper bound | not estimated; 7–18 % of own essential-bit hits fatal (contaminated, §2.7) |

Note the thesis quotes two different sizes for itself: "2133 LUT and 18.5 BRAM tiles in total, of which the
scrubber IP core … 1613 LUT and 36 RAMB18" (T:L1446–1447) versus 3289 LUT / 20 BRAM for the same S2G64
configuration (T:L2068). The first predates hardening and test logic; the text never reconciles them [V].

**What the 2-D code buys over ECC-only repair, from the thesis's own data** [V, Appendix A]. Clustering the
CERN static-bit upsets into particle events (8-neighbour connectivity in (minor, bit) within a column and
capture): 18,517 events; 49.9 % are single cells; 47.0 % are two-frame pairs with one bit per frame, which
any ECC-only scrubber repairs frame by frame; **3.2 % (588) have two or more bits in some frame** and need
more than SECDED. Of the 938 static multi-bit frames, 730 are two-bit and 630 of those are adjacent pairs,
which SEM enhanced repair also corrects. What is left as unique to the 2-D code over SEM enhanced repair is
about 300 frames in 27,553 (≈ 1.1 %): non-adjacent pairs (mostly coincidences in a 40.8 s window), 3-bit
(161), 4-bit (45, half of them undetectable — §2.5) and 5-bit (2) frames. On GSI the increment is 2 events
in 5,825.

**Minimal credible comparison** (in order of cost):

1. *Paper comparison, half a day*: the table above in the thesis, plus the `coverage.py` model extended with
   an `enhanced` configuration (1-bit + adjacent 2-bit) and a `replace` configuration, on the same data.
   This alone answers "why not SEM?" with numbers, whichever way they fall.
2. *Same-board build, 1–2 days, no beam*: instantiate SEM IP (it is in the Vivado IP catalogue) on the Zybo Z7-10 with the same PS design. Report post-route LUT/FF/BRAM, its own essential-bit
   count from the `.ebd`, detection and correction latency for the same single-bit and adjacent-pair
   vectors using SEM's own injection port, and its behaviour on a 3-bit and an aligned 4-bit pattern.
   Caveat to state: SEM injects through its own port, so the vector lists are comparable, the injection
   mechanisms are not.
3. *Self-vulnerability on equal terms, 1 day more*: run the supervised essential-bit campaign (with the
   corrected lists of A:§7) against the SEM build's own columns. This is the only comparison that tests
   the claim implicit in Chapter "Self-Hardening": that the hardening bought something.

### 2.4 The beam dataset: validity of what the model is fed

1. **The GSI 2019 set is not from the device the thesis names** [V/I]. T:L273 says the irradiated part is
   "specifically the larger `xc7z020`, whose readback exposes the 10,009 frame addresses used throughout
   the analysis" for both campaigns. The CERN file fits that: frame index ≤ 10,006, rows {0,1}, columns
   0–73. The GSI file does not: frame index up to **32,965**, row addresses **0–5**, columns up to **107**
   [V]. That is roughly 33,000 frames, i.e. a part three times larger; the count matches an XC7Z045-class
   device [I — device identity inferred from frame count; that it is not a 10,009-frame part is certain].
   The thesis must name the GSI device and stop saying both campaigns share the XC7Z020 geometry. The GSI
   export also has no header row and its `readback_capture` and `is_angled` columns hold integers 4–16 and
   0–9 [V], so "angle" in GSI is not the boolean the schema table (T:L2431–2462) documents.
2. **38.6 % of the "CLB upsets" are masked dynamic bits** [V]. Of 46,812 CERN CLB records, 18,064 have
   `masked_bit = 1`; every one carries a `Latch=…` or `Ram=…` logic-location tag and they sit only in
   minors 31–35. The pipeline keeps them on purpose (T:L427–429: a masked bit is kept if the `.ll` file
   identifies it as a latch). They are flip-flop capture cells and LUT-RAM contents — user state. A
   configuration scrubber does not own them and Frame-ECC treatment of them differs; they should not be
   in a configuration-upset coverage figure. `coverage.py` filters on `block_type == 'CLB'` only [V].
3. **The "hot columns" are those masked bits, not a validation of the decode** [V]. T:L737–744 reads the
   concentration in columns 62, 63, 66 ("each with ~4,000 CLB upsets") as "expected (only used, essential
   logic produces observable functional-relevant upsets)". A readback-versus-golden difference sees every
   configuration cell whether used or not. In the data the three columns hold 3,769 + 3,640 + 3,536 of the
   masked records; the static records are spread over all 74 columns (largest column count 879) [V]. The physical
   explanation in the thesis is wrong and Figures `fig:column`/`fig:heatmap` show circuit state, not SEU density.
4. **The high-multiplicity tail is the same contamination** [V]. Table `tab:mult` (T:L711–721) lists 62 + 14
   frames with ≥ 6 bits and the text sizes the interleave "against the angled tail" (T:L707–709, L792–793).
   On static bits the largest frame multiplicity in the whole CERN set is 5 (two frames); every ≥ 6 frame
   (multiplicities 8, 11, 12, 32, 48 and the 64/200/1600-bit ones) consists of masked bits. The "five-bit
   and larger clusters appear at angle" statement rests on two static frames.
5. **The adjacency "key finding" is a CERN-only result** [V]. CERN: 644 of 780 two-bit frames have Δb = 1
   (630 of 730 static); but 132 (17 %) are ≥ 40 bit positions apart, which the text dismisses as "a handful"
   per separation (T:L676–677). GSI: **2 of 103** two-bit frames are adjacent; 99 are ≥ 40 apart. In GSI,
   intra-frame MBUs essentially do not occur (2 events in 5,825 static events) and multi-cell events are
   2.2 % of events against 49.4 % at CERN. The thesis reports the two MBU shares (3.3 % vs 1.5 %, T:L653–662)
   and never discusses that the campaigns disagree by more than an order of magnitude on the very structure
   the design is motivated by. Different ions, LET, tilt, device, or window? It has to be explained.
6. **Unreported result that helps the thesis** [V]. Adjacent-frame pairs (minor m, m+1, |Δb| ≤ 3) occur
   10,542 times with m even and **once** with m odd in the CERN static data (128 : 0 at GSI). Frames are
   physically paired (2k, 2k+1); charge sharing does not cross from 2k+1 to 2k+2. Only one static event in
   18,517 spans three frames. Consequences: subgroup = minor mod 2 is exactly the matched interleave, and
   deeper interleave (S = 4, 8) has no physical-adjacency justification at all — its measured benefit is
   against coincidences in the long beam window only. This belongs in Chapter 7 with a figure; it is the
   strongest quantitative support the S = 2 choice has, and it also answers the "physical versus logical
   adjacency" question of §2.10.
7. **"Events" versus "frames" versus "bits"** [V]. The thesis's "SBU events" (31,598, T:L659) are frames with
   one upset bit. About two thirds of them are halves of two-frame particle events. Per particle event the
   multi-cell fraction at CERN is 49–50 %, not 3.3 %. The 3.3 % figure is the share of *frames* with ≥ 2
   bits. Both are valid; the thesis uses the word "event" for the frame-level quantity and an examiner
   familiar with reference 8 will object.
8. **Window** [V]. Median interval between CERN captures is 40.8 s with a median of 31 static upset bits
   per capture; GSI 13.1 s, median 20, maximum 356. Upsets do not accumulate across captures (46,588 of
   46,700 CERN sites appear once), so there is no double counting. But every multi-frame "event" of four
   or more frames in one column used for the replay (T:L2124–2134) is a coincidence of independent ions in
   one window, not a single-particle pattern. The thesis says the window "over-states coincidence"
   (F:§4, §16.3); it should also say that the replay therefore tests accumulation handling, not MBU shapes.
9. **Transfer to the target part** [J]. CERN data are XC7Z020, GSI apparently a larger 7-series part, the
   scrubber runs on an XC7Z010. Same 28 nm process and frame format, so the *shape* statistics plausibly
   transfer (T:L273 asserts "transfer directly"). What does not transfer without argument: rates
   (flux, LET spectrum of ultra-high-energy Pb/Xe versus an orbit or atmospheric spectrum), and the
   column mix (Z7-10 has 94 scrubbed columns with 36/28/30/43 minors). No particle species, LET, energy or
   fluence appears anywhere in the thesis; the SEFUW abstract gives 150 A GeV/c, LET 8.8 and
   12.45 MeV·cm²/mg, > 10⁶ ions/cm² for CERN [V, fetched]. These belong in Chapter 3.

### 2.5 The coverage model

**What it is** [V, `campaign/2026-09-01_validation/coverage.py`]. For every (capture, half, row, column) it
lists the upset frames and applies a rule per frame: one bit → corrected; multi-bit → corrected if it is
the only multi-bit frame of its subgroup (minor mod S), or if exactly two single-bit frames share a
syndrome; otherwise uncorrected. Coverage = corrected frames / upset-bearing frames. G does not appear in
the model at all (group = column); the syndrome-store limit (2G entries, T:L2080–2084) is not modelled.

**Reproduction** [V]. My stdlib re-implementation gives exactly the thesis's numbers: CERN 32,691 upset
frames, 66 uncorrected at S = 2 (99.80 %), 0 at S = 4; GSI 7,101 frames, 0 uncorrected. The arithmetic is right.

**What the number means and does not mean.**

| Question | CERN 2018, S = 2 | Source |
|---|---|---|
| Thesis headline: corrected / upset frames, all CLB records | 99.80 % (66 uncorrected of 32,691) | T:L2127–2130; reproduced |
| Same, over multi-bit frames only (single-bit frames need no 2-D code) | 93.96 % (1,027 / 1,093) | [V] |
| Same, over upset *bits* | 73.1 % (12,589 bits in the 66 frames) | [V] |
| Same, per column-window (all frames of the column corrected) | 99.88 % (24 bad of 20,032) | [V] |
| Static bits only (`masked_bit = 0`), frames | 99.99 % (2 uncorrected of 27,553) | [V] |
| Static, multi-bit frames only | 99.79 % (936 / 938) | [V] |
| No interleave (S = 1), static, frames | 98.01 % (549 uncorrected) | [V] |
| ECC-only (single-bit) on static frames | 96.6 % (26,615 / 27,553) | [V] |
| **Detection-aware**: frames with zero Frame-ECC syndrome counted as not corrected, all records | **99.69 %** at S = 2, **99.72 %** at S = 4 (93 invisible frames) | [V] |
| Detection-aware, static bits | 99.91 % at S = 2, 99.92 % at S = 4 (23 invisible frames, all 4-bit) | [V] |

Observations:

1. **The 0.20 % residual and the whole S = 4 argument are artefacts of the masked records** [V]. On static
   bits the model leaves 2 frames uncorrected at S = 2. T:L2077–2079 justifies S = 4 by "closes 64 % of the
   events S = 2 leaves uncorrected (179 → 64 of 32,691)" at a price of seventeen block RAMs; those figures
   are from the superseded rule and are dominated by frames with 32–1600 masked bits. With §2.4 item 6
   (no cluster spans more than a frame pair), the data give no reason to build S = 4 on this part.
2. **The model ignores detectability** [V]. The 7-series frame ECC syndrome is the XOR of the position codes
   of the flipped bits plus an overall parity bit (formula in Appendix A, validated against two syndromes
   in the repo: low twelve bits `0x653` ↔ word 24 bit 19 at T:L1558, `0x1EFB` ↔ word 92 bit 27 in today's capture). Any
   even-multiplicity pattern whose position codes XOR to zero raises no flag at all. A run of four adjacent
   bits starting at a multiple of four is such a pattern. F:§14.1 saw exactly this on silicon (`0xF000`:
   "not seen … whether the vertical parity quietly corrected it is not known"), and the thesis repeats it
   in one clause (T:L2018: "four adjacent bits produced no capture at all") without drawing the
   consequence. In the CERN static data 23 of the 45 four-bit frames have a zero syndrome; over all
   records 93 frames do. The scrubber is ECC-triggered (T:L1450–1451: the handler "leaves its idle state
   only when the Frame-ECC reports an error"), so these frames are never repaired, yet the model counts
   every one as corrected. **"100 % at S = 4" is therefore false on the model's own data**: S does not
   help an undetected frame. Whether a parity mismatch without an ECC flag raises anything in the RTL is
   stated nowhere; F:§14.1 left it open. It is the first thing to settle, because the vertical parity is
   computed on every pass anyway and would make every such frame detectable.
3. **The model has no mis-correction outcome for the mixed code** [V] (`res['both']` never increments
   `miscorrected`); F:§4 states "the mixed code never does this — it either corrects or declines". §2.6
   shows a counter-example on silicon. Worse, the two gaps interact [I]: an ECC-invisible frame is by
   definition an "unseen" errored frame in its subgroup. If any other frame of that subgroup is flagged,
   the handler sees a single-frame subgroup and applies the full parity difference to the flagged frame,
   copying the invisible pattern into it. Afterwards the two frames carry the same invisible pattern, the
   subgroup parity cancels, both syndromes are zero: a second frame has been corrupted and the device
   scans clean. In the CERN records this configuration (invisible + visible frame in one S = 2 subgroup
   within a capture) occurs 33 times, all with masked-bit frames; 0 times on static bits [V]. At orbit
   rates the coincidence is rare; the point is that the failure is silent and that the model, the bench
   and the campaigns cannot see it.
4. **What else the model leaves out** [V by reading the code]: upsets in the scrubber's own fabric (the
   docstring promises a `both_hard` configuration "accounted separately"; no such code exists); upsets in
   the golden store; upsets arriving during an episode or between the detection pass and the parity pass;
   errors in the 13 ECC bits of word 50 (0.33–0.63 % of upset frames [V]; relevant because the ECC-located
   path cannot address them — in today's capture such a syndrome decodes to word index 103); the 2G
   syndrome-store limit; BRAM-content frames (dropped by the CLB filter: 42,675 CERN and 4,087 GSI records
   are never evaluated).
5. **Model validation is thin and one-directional** [R]. Agreement with silicon is "297 of 300" (T:L2129)
   after the rule was changed *to match* the first 300 replays, then 24 disagreements in the next 355
   (F:§19.3), all of the form "model says uncorrectable, silicon corrected". A model that was fitted to
   the first sample and is then wrong 6.8 % of the time on the second, always in the same direction, is a
   lower bound on capacity, not a validated predictor. The replay cannot test items 2 and 3 above: it
   plants what the injector can plant, in injectable columns, with all frames present before release.
6. **Sensitivity to S and G.** S: reported for 2, 4, 8 at frame level; see item 1. G: none in the model.
   No sensitivity to the window length is given although it is the dominant assumption (F:§4 does a
   Poisson scaling with the wrong sweep time, 3.3 ms, later measured at 6 ms; the thesis text no longer
   contains that scaling at all).

**Is 99.8 % / 100 % still honest?** [J] Not as a headline. It is a reproducible output of a capacity model on
a dataset that is 39 % non-configuration bits, expressed over a denominator that is 97 % trivially
correctable, blind to undetectable patterns and to the mis-correction mode observed today, with the GSI
half coming from a different device that contains almost no intra-frame MBUs. An honest restatement:
"On the static configuration upsets recorded at CERN 2018 (XC7Z020), a capacity model of the code corrects
936 of 938 multi-bit frames at S = 2 within a 40 s accumulation window; 23 of those frames (aligned 4-bit
runs) would not be detected by Frame-ECC; the model does not represent mis-correction, self-upset or
arrival during correction. GSI 2019 contains too few multi-bit frames (≤ 67 static, 2 adjacent pairs) to
test the code." Every figure in that sentence is in Appendix A.

### 2.6 The mis-correction captured today, and what it changes

**What the capture shows** [V — `campaign/2026-11-23_ila/20_hunt_noguard_events_i1.csv` decoded with
`vivado/ila14_events.py`; pattern c19 = `0x400988` w50 b2, `0x400989` w50 b1, `0x40099A` w92 b27,
`0x40099B` w92 b27, released from HOLD]:

* t = 29 µs: the pass in progress flags only minors 26 and 27 (syndrome `0x1EFB` each). Minors 8 and 9 were
  behind the scan head at release. The handler records 2 syndromes, one frame per subgroup
  (`single_frame_in_subgr = 3`).
* t = 76–92 µs: both are corrected with `err_corr_single_frame` + `correct_using_parity`, i.e. the frame is
  XORed with its subgroup's (golden ⊕ calculated) parity. That parity was recomputed over the whole column
  and contains the errors of minors 8 and 9 as well.
* t = 104–123 µs, next pass: four frames flagged — minor 8 `0x1004`, minor 9 `0x1002`, **minor 26 `0x1004`,
  minor 27 `0x1002`**. Frames 26/27 no longer have their own error; each now carries its subgroup-mate's.
* From t = 130 µs the same episode repeats about every 93 µs with identical syndromes, the algorithm
  requesting the ICAP and writing each time (`ep_had_write`). The host log for that iteration reports
  `ecdone+43615`, all four frames dirty, 36/6/53/7 re-captures, handler busy 89 %: a *writing* livelock.
  Mark-and-skip does not engage because its criterion is write-less episodes (H:§1, S1 class).

**Scope of the evidence** [V]. One clean capture: 1 failure in 42 landed, non-void iterations of runs
20–26 (2.4 %, 95 % CI 0.06–12.3 %). Four more iterations are VOID(axi) with frame `0x400988` dirty and
64–89 re-captures, which looks like the same class but is confounded by the AXI fault. The build is a
guard-less scratch bitstream because column 19 is otherwise refused by the injector guard (it is one of the
columns holding the interconnect's SRL FIFO, T:L2207–2209). No written analysis exists in the campaign
directory.

**What generalises** [I]. The corrector combines two views taken at different times: the syndrome list of
pass k and the parity difference of pass k+1. Whenever the subgroup holds an errored frame that is not in
the syndrome list, the single-frame parity correction writes that frame's error pattern into the listed
frame. Ways to get an unlisted frame: (a) a multi-frame event or two independent upsets straddling the scan
head (probability per such event of order Δminor / frames-per-sweep, about 0.3 % for frames 18 apart);
(b) an upset arriving in the subgroup between the detection pass and the parity pass (~40–100 µs);
(c) an ECC-invisible frame (§2.5 item 2) — always unlisted; (d) a frame whose event was filtered, masked or
dropped (2G store full, masked-FAR list, HOLD/freeze in test). After the import, if both frames are
single-bit and ECC-locatable the next episode can repair them one by one [I, consistent with F:§14.2 case C
but not shown in this capture]; if the pattern is in the ECC bits of word 50 (today's case), even, or
invisible, the state is stable. This also explains the long-standing "CERN_0" replay failure and the
"second regime — busy 100 % with the algorithm writing continuously" of F:§16.4.

**Thesis statements that are now wrong or unsupported** [V for the locations]:

* T:L2043–2044 "nothing is written, so there is no mis-correction"; defence slide L459 "Beyond it a
  livelock, no mis-correction".
* T:L2130–2134 "episode bookkeeping across several corrections in one group" and T:L2186–2188 "the four-frame
  column-19 failure is a race, landing and correcting perfectly when readbacks are interleaved" — the
  mechanism is now known and it is a design property, not bookkeeping.
* T:L2212–2216 presents the `exact` flag as "what would expose a silent mis-correction"; it was applied to
  single-bit vectors on otherwise clean columns, the one situation where the mechanism cannot occur.
* T:L1602 "The verified frame contents match the golden model bit-exactly after every correction" is
  true for the listed bench phases; H:§6 reports that at S = 4 a 16-frame burst leaves frame 52 "written
  back with 1206 wrong bits" in the same bench, and that at S = 2 a column-1 frame is "first written back
  with ~1119 wrong bits and converges only after ~10 write-backs". Wrong write-backs were already visible
  in simulation and are not mentioned in the thesis.

**The cheap guard the code already permits** [I — a design proposal, not tested]. The frame ECC is linear.
The pattern P about to be XORed into frame A must satisfy syndrome(P) = stored syndrome of A. If the parity
difference also contains frame B's error, syndrome(P) = s_A ⊕ s_B ≠ s_A unless s_B = 0. Computing the
13-bit syndrome of the 101-word pattern while it streams through the merge state is one XOR tree and a
comparator; a mismatch vetoes the write and raises a flag. On today's capture it would have vetoed both
writes (`0x1EFB ⊕ 0x1004 ≠ 0x1EFB`). It does not cover case (c); that needs an independent per-frame
signature (§3, item 2). As a property — "the scrubber never writes a frame whose applied pattern is
inconsistent with that frame's observed syndrome" — it is also the natural formal target.

### 2.7 Reliability argument: absent; a sketch of what it should contain

**Fact** [V]: the words FIT, MTBF, availability, cross-section (of the scrubber) and any orbit or environment
do not appear in the thesis as quantities. The TRM asserts detection is "roughly three orders of magnitude
faster than typical orbital upset intervals" (`scrubber_technical_doc.tex` L392–394) with no rate behind it.

**The calculation the thesis should contain.**

1. *Environment.* Pick one or two reference environments (e.g. LEO 500 km / GEO solar-min behind 100 mils Al;
   or sea-level/avionics neutrons if the target is terrestrial). Per-bit upset rate
   λ_bit = ∫ σ_bit(LET) · Φ(LET) dLET with the Weibull fit of the configuration-cell cross-section from the
   group's own characterisation (TNS 2021; refs 9–10 of §2.2 for cross-checks), via CREME96/OMERE/SPENVIS;
   for neutrons, the 7-series CRAM row of UG116. Convert bits to events with the measured cluster-size
   distribution (§2.3: 1.55 static bits per event at CERN), as reference 8 prescribes.
2. *Device raw rate.* Λ_dev = λ_bit · N_cfg, with N_cfg = 5,153 × 3,232 = 16.65 Mbit for the XC7Z010 (10.50
   Mbit in the 3,250 scrubbed frames).
3. *User design without mitigation.* Λ_user = λ_bit · N_ess,user (from the user design's `.ebd`; UG116's
   typical device vulnerability factor is 5 %, worst case 10 %).
4. *What scrubbing changes.* An upset's residence time drops from "until reconfiguration" to
   T_det + T_corr ≈ 6 ms + 60 µs (T:L1965–1966, L2221–2226). For a TMR-protected user design the failure rate
   becomes the rate of a second, TMR-defeating upset inside that residence time, ∝ Λ_user² · T_res. For an
   unprotected design scrubbing shortens error duration but not error occurrence. The thesis never says
   which user-design model it assumes; without one "coverage" has no reliability meaning.
5. *Residual uncorrected events.* Λ_resid = λ_event · N_cfg · u, with u = capacity misses + ECC-invisible
   patterns + mis-corrections (§2.5–2.6), each persisting until an external action.
6. *The scrubber's own failure rate.* Λ_self = λ_bit · N_ess,scr · p_fatal, split into "scan stopped"
   (alarmed by heartbeat) and "blind" (silent until a canary); plus the golden store,
   Λ_gold = λ_BRAM · N_golden (32 golden RAMB18 ≈ 0.58 Mbit at S = 2, F:§17.2), each hit causing a re-initialisation with
   the absorb-a-pending-upset hazard of T:L1830–1841.
7. *Availability.* Unavailable (unprotected) time per event class: T_alarm + T_reprogram (66 ms or ≈1.2 s,
   plus 4.3 s over JTAG — a PS/PCAP figure is needed, T:L2298–2308).
8. *Net figure against a baseline.* Compare Λ_resid + Λ_self for this design with the same sum for an
   ECC-only scrubber of SEM's size.

**Inputs available in the repo** [R unless marked]: N_cfg and frame map (`devicefiles/Zynq7010_column_map.txt`,
T:L1681–1685); scrubber essential bits, 436,231 in 465 frames (F:§16.1 — but from the shifted list, without
the BRAM/DSP/clock/CFG interconnect columns, and including the AXI/test logic of those columns; A:§2, §6);
p_fatal: prod 24/200, s4g64 14/200, per used-mux hit 16/88 and 9/88, test build not measured (A:§6);
stopped/blind split (T:L2264–2272); alarm and recovery latencies; scan and correction times; event shape
statistics (Appendix A). **Missing**: σ_bit(LET) (in the group's publications, not in the repo), an
environment, BRAM cross-section, the per-build `.ebd`/`.dcp` for prod and test (A:§1: lost in `/tmp`), any
p_fatal for an alternative scrubber.

**A first-order, unit-free version with today's numbers** [I — every input carries the caveats above].
Fraction of all configuration upsets on the device that are fatal to the scrubber:
c = N_ess,scr · p_fatal / N_cfg = 436,231 × (0.07…0.18) / 16.65 M ≈ 0.18–0.47 % of bits, ≈ 0.3–0.7 % of
particle events. Fraction of events only the 2-D code repairs: ≈ 3.2 % against ECC-only repair and ≈ 1–1.5 %
against enhanced repair in the CERN heavy-ion data; ≈ 0.03 % in the GSI data. If "event requiring a
reconfiguration" is the metric, this design needs one for roughly 0.4–0.8 % of events (self-fatal +
residual) where SEM enhanced repair would need one for roughly 1–1.5 % in a CERN-like, MBU-rich
environment — a real but modest gain — and it is *worse* than an ECC-only scrubber by an order of
magnitude in a GSI-like, MBU-poor environment. Weighted by a 5–10 % vulnerability factor (a multi-bit frame
matters only if it hits user-essential bits, a scrubber-fatal hit always removes protection), the unique
benefit and the self-inflicted cost are the same order of magnitude even at CERN. The thesis needs this
paragraph, with better inputs, more than it needs another injection campaign.

### 2.8 Statistics

No confidence interval appears anywhere in the thesis. Exact binomial (Clopper–Pearson) 95 % intervals for
the figures the conclusions rest on [V, computed today]:

| Claim (location) | n | Point | 95 % CI |
|---|---|---|---|
| First live-scan campaign 12/12 (T:L1645–1665, abstract) | 12 | 100 % | 73.5–100 % |
| Double-injection stress 28/28 (T:L1875–1877) | 28 | 100 % | 87.7–100 % |
| Honest campaign 147/150 (T:L1965–1966) | 150 | 98.0 % | 94.3–99.6 % |
| Final verdict, test build 148/150 (T:L2221–2226) | 150 | 98.7 % | 95.3–99.8 % |
| Beam replay 299/300 (T:L2125) | 300 | 99.67 % | 98.2–99.99 % |
| Beam replay 653/655 (T:L2399) | 655 | 99.69 % | 98.9–99.96 % |
| Supervisor recoveries, 0 failures in 303 (T:L2298) | 303 | 0 % | 0–1.2 % |
| Self-upset self-healed 249/293 (T:L2111) | 293 | 85.0 % | 80.4–88.9 % |
| Fatal, prod 24/200 (T:L2264–2272) | 200 | 12.0 % | 7.8–17.3 % |
| Fatal, s4g64 14/200 | 200 | 7.0 % | 3.9–11.5 % |
| Fatal per used routing mux, prod 16/88 (A:§6) | 88 | 18.2 % | 10.8–27.8 % |
| Golden re-learn with error present, 1/150 (T:L1976) | 150 | 0.67 % | 0.02–3.7 % |
| Mis-correction livelock, 1 of 42 landed iterations (§2.6) | 42 | 2.4 % | 0.06–12.3 % |

Structural weaknesses beyond interval width [V for the facts, J for the weight]:

* **One board, one die.** Every silicon number is from a single Zybo Z7-10. No second device, no
  temperature or voltage variation, no long soak beyond 119 minutes (T:L2300).
* **One placement per configuration, and placement is the dominant variable.** The same bit is fatal in one
  build and harmless in another (A:§3); the "4 % vs 12 %" contrast is one placement each, measured with
  mismatched lists. Seeds/placements are not replicated, so no variance can be attached to any
  self-upset figure.
* **Vector lists are reused, not resampled.** The same 150 vectors are run on every build and cycled in the
  soaks; "402 trials" on the test build are 200 targets run twice with a fixed seed (A:§6). The effective
  sample size is the number of distinct targets.
* **Vectors are single-bit.** The 150-vector campaigns contain no multi-bit, multi-frame or word-50
  patterns; the multi-bit evidence is the 12-injection campaign, the capacity table (3 repeats per case,
  T:L2026–2038) and the replay.
* **The per-bit outcome is stochastic** (37 of 300 verdicts changed between two runs, T:L2166–2168), yet
  most targets were tried once.
* **No beam test of this implementation.** All beam evidence is of the device, re-used as a pattern
  library. "Radiation-beam validation" is the last bullet of future work (T:L2426).
* **Injection is not radiation.** Columns 19–24 are refused, type-1 frames cannot be written, flip-flop
  state cannot be upset, and upsets are planted between scan passes by a client of the same arbiter; a real
  strike can land mid-frame-write, in the clock tree, or as a SET.

### 2.9 Threats to validity

**Fact** [V]: there is no such section. The nearest text is T:L2332–2342 ("What the round says about
measurement"), which is about the author's own measurement errors, and the caveat at T:L797–802 on observed
counts versus cross-sections. A section is required. Minimum content:

* *Construct validity*: "coverage" unit and denominator; frame vs event; masked bits; detectability; the
  capacity model as an upper bound that was tuned on part of its validation sample.
* *Internal validity*: injector as a client of the DUT's own arbiter; test-mode logic present in the build
  under test (prod cannot run HOLD/replay, T:L2314–2315); target lists derived from a mis-indexed `.ebd`
  (A:§2) and, for one build, from another bitstream; JTAG polling latency shaping what "detected" means;
  the supervisor as a host script; reuse of fixed vector lists; the watchdog/golden re-learn history as an
  example of a hardening feature changing the measured quantity.
* *External validity*: one board, one die, one placement per configuration, room temperature; data from an
  XC7Z020 (and a larger part at GSI) applied to an XC7Z010; ultra-high-energy heavy ions versus any target
  environment; beam-test accumulation windows of 13–41 s versus a 6 ms scan; empty user design (the
  scrubber and an AXI interconnect are the only logic — routing congestion, LUT-RAM, SRLs and BRAM of a
  real design are absent).
* *Conclusion validity*: sample sizes and intervals of §2.8; non-replicated placements; post-hoc rule
  changes (verdict definitions, coverage rule).
* *Residual hazards stated as such*: mis-correction on partial view; ECC-invisible patterns; golden re-learn
  absorbing an upset; self-upset blind/dead classes; SEFIs and global-signal SETs (the group's own TNS 2021
  headline effects, which no scrubber repairs).

### 2.10 Scope gaps

* **BRAM contents** (block type 1). Not scanned, not correctable, not injectable (T:L2186). 42,675 of the
  89,487 CERN records are BRAM-type and are dropped before analysis. The scrubber itself keeps its reference
  in BRAM. The thesis should state that user BRAM needs its own ECC/TMR and quantify the golden store's
  exposure (§2.7 item 6).
* **PS side.** The PS is assumed alive and benign: it must hand PCAP to ICAP and kick the core (T:L1412–1417),
  and any future supervisor lives there. PS SEFIs, the PCAP/ICAP ownership switch needed before a
  PS-driven reprogram, and what happens to the scrubber across a PS reset are not discussed.
* **Dynamic frames: LUT-RAM and SRL — which the design itself uses.** The calculated-parity memory is in
  LUT-RAM (TRM L346, L359) and the block design's AXI interconnect keeps an SRL FIFO in columns 19–24. The
  thesis reports that reading and writing such a frame back "restores a stale FIFO into a live bus"
  (T:L2189–2192) and guards the *injector* against it. It does not say what the *corrector* does when a
  real upset lands in one of those frames: the same read-modify-write would be issued [I]. Whether those
  frames are masked from correction in the production build, and what protects a user design's LUT-RAM/SRL
  frames, must be stated. A build-time mask derived from the `.msk` file is the standard answer and is not
  implemented (a manual `masked_frames` generic exists, T:L1676–1677).
* **Partial reconfiguration.** A PR event changes frames legitimately; the golden parity would flag and then
  "correct" the new module back towards the old parity, or mis-correct. No interface exists to suspend a
  region or re-learn a group; re-initialisation is all-or-nothing.
* **Portability.** Geometry is a hand-measured package for one part (T:L1681–1685, L2527–2531); S must be
  a power of two (T:L1726–1729); S = 8 does not fit the XC7Z010 (T:L2072). The TRM says retargeting to an
  XC7Z020 means updating the IDCODE and tables (L951) — untested. UltraScale exposes less through
  `FRAME_ECCE3` (T:L895–897). No second part has been built.
* **Physical vs logical adjacency.** The thesis asserts the interleave "is matched to the measured
  adjacent-frame cluster width" (T:L818–819) but shows no layout evidence. §2.4 item 6 supplies it: pairs
  are (2k, 2k+1) only. Add it. Still unaddressed: clusters across a column boundary (different groups, so
  harmless), across the top/bottom boundary, and the `(0,16)`/`(0,32)` same-bit vectors the thesis itself
  reports (T:L588–591) — frames 16 and 32 apart are in the *same* subgroup for every S ≤ 16, and a same-bit
  pair cancels in the vertical parity. The thesis attributes them to "fabric periodicity" without saying
  whether they are simultaneous upsets; if they are, they are the worst case for this code and deserve a
  count.
* **The ECC word.** Upsets in the 13 check bits (word 50) are 0.3–0.6 % of upset frames; the ECC-located
  path cannot address them and they are the ingredient of the one deterministic replay failure.
* **SEFI / global effects.** Out of scope for a scrubber but must be named, with the supervisor as the answer.

### 2.11 Statements in the thesis that the repo's own later analysis contradicts

All of these are [V] as to location; the contradicting source is given.

| Thesis text | Problem |
|---|---|
| T:L199, L996, L1483–1488, L2507: injector "ICAP/ECC limitation", "fixed, correctable error … regardless of the word/mask" | Retracted at T:L1551–1565; four stale copies remain. |
| T:L2231–2233: the two 11/11 vectors "are failures of the injector" | A:§5: readback-masked, never-set positions — not configuration cells; valid vectors are 148. |
| T:L2242, L2254–2255, L2325–2326: `0x401405` is "in the scrubber's own readback path"; frame `0x40150E` is "a hot spot in all three placements, and why is open" | A:§3–4: `0x401405` shorts a net one level in front of the ICAP write-data register; column 42 is the RAMB18_X1 interconnect (parity-memory data); the s4g64 bit is in `0x001508`, a different frame. |
| T:L2322–2324, L2416–2417: "marked non-essential by the vendor's essential-bits file" | A:§2: it is essential; `selfupset_ebd.py` indexes the `.ebd` one frame early. |
| T:L2275–2278, L2305–2306, L2404: "402 test-build trials … 4.0 %", "about 4 % … test placement and about 12 % on the production one"; "placement or list purity is not known" | A:§6: 200 targets run twice; list built from a different bitstream; ≈ 81 % of "essential" targets truly essential; comparable numbers are prod 12 %, s4g64 7 %, test not measured. |
| T:L2109–2113: essential-bit hits "with non-essential bits of the same frames as controls … Controls were clean"; "clock-row and bus hits" | A:§2, §8: control arm is 5–9 % essential; word 45 is not the clock row (HCLK is word 50). |
| T:L1934: columns 0–17 and 28–33 "never are" injectable, presented as an injector property | A:§1: those FAR columns contain no PL tiles on this part. |
| T:L1446–1447 vs T:L2068: two resource figures for one configuration | Unreconciled. |
| T:L2043–2044 and defence L459: "no mis-correction" | §2.6. |
| T:L2318–2321, L2413–2414: hit-storm self-check "not taken" | Exists on branch `feature/hit-storm` in simulation only (H:§7); say so, and say that captures-per-pass was the wrong quantity (H:§1). |

---

## 3. Missing functionality worth adding

Effort is engineering time for someone who knows the code, bench included, board time separate. "Claim"
says whether a sentence in the thesis changes. Ranks: D = value/effort for the defence, IP = for a usable core.
All of this section is [J] except where a repo fact is cited.

| # | Addition | Why it matters | Effort | Changes a thesis claim? | D | IP |
|---|---|---|---|---|---|---|
| 1 | **Syndrome-consistency veto on parity writes** (§2.6): compute the Frame-ECC syndrome of the pattern about to be applied; write only if it equals the frame's stored syndrome; else flag and re-scan. Plus a sticky `miscorrect_vetoed` counter. | Removes the one demonstrated mis-correction path for all ECC-visible cases; turns "no mis-correction" from false into a checked invariant. | 2–3 days RTL + bench; half a day on the board (c19 ×50, replay 655, capacity set). | Yes — restores the safety claim, with stated limits. | 1 | 1 |
| 2 | **Per-frame signature store** (16–32-bit CRC per frame in BRAM, ~3,250 entries, checked on every pass; also verify-after-write). | Detects ECC-invisible frames (§2.5), attributes an error to a frame independently of the syndrome list (closes §2.6 case c), verifies every write. This is what SEM's enhanced repair keeps. Costs ~1–3 RAMB36, far less than S = 4's seventeen. | 1–2 weeks. | Yes — detection becomes "all patterns up to CRC aliasing"; makes "100 %" arguable. | 4 | 2 |
| 3 | **Hit-storm self-check to silicon** (already written, branch `feature/hit-storm`, GHDL only; H:§7–8 lists the six silicon tests). Add the S2 criterion H:§5.1 could not bench (write-less episode despite an ECC-locatable single-bit frame). | The writing-livelock class (self-upset S1, and §2.6) is currently caught only by a 1.2 s host canary. | 1 day build + 1 day board. | Yes — "flagged in milliseconds" becomes measured or is dropped. | 2 | 4 |
| 4 | **Statistics counters and an event log**: saturating 32-bit counters for corrected single-bit, corrected multi-bit (parity path), write-less episodes, vetoes, beyond-capacity, golden re-inits, watchdog fires, storm faults; a last-N (16–64) FIFO of {FAR, syndrome, path taken, pass number}. | Today the only event record is a single-slot capture latch polled over JTAG and 3-bit wrapping counters (T: Table `tab:regmap`; TRM L891–892). No beam test, soak or field use is possible without counts; every CI in §2.8 would have been cheaper. | 3–4 days. | No, but it enables the measurements several claims need. | 3 | 3 |
| 5 | **Interrupt output** (level, sticky, maskable): uncorrectable/beyond-capacity, self-fault, golden re-init, log watermark. | A PS supervisor that polls is the Tcl script again. `SELF_FAULT` exists as a port on the branch only. | 1 day with #4. | No. | 6 | 5 |
| 6 | **PS supervisor, bare-metal first**: heartbeat + canary + reprogram through PCAP (switching `devcfg` ownership back), then the kick sequence; later a Linux driver. Measure alarm and recovery latency from the PS. | The thesis's stated "honest limit" is that the supervisor "exists only as a Tcl script on the host" (T:L2161). This removes the caveat and gives a real recovery time instead of 4.3 s over JTAG. | 1 week bare-metal; Linux driver 1–2 weeks more. | Yes — headline limitation becomes a demonstrated subsystem. | 5 | 6 |
| 7 | **Start-up BIST**: after golden init, inject a single and an adjacent pair into a reserved empty frame with the on-chip injector, require detection, correction and CRC/readback match, then report pass/fail in a status bit. Reuse as the canary. | Tests the correction path, not just liveness, at every boot and on demand; the canary of T:L2258–2260 only checks capture. | 3–4 days (injector and readback exist). | Mild — "self-test" becomes a feature. | 7 | 8 |
| 8 | **Uncorrectable-event escalation policy**: defined ladder — retry N passes → mark-and-skip (exists) → IRQ → PS rewrites the frame/column from the golden bitstream via PCAP ("replace") → full reprogram. | Today beyond-capacity ends in "mask for ~5 s and retry" (T:L2115–2118) forever. A hybrid of the Stoddard-2017 kind makes the residual a latency, not a coverage, question. | 1–2 weeks (needs #5, #6). | Yes — coverage statement becomes "all detected events, at two latencies". | 8 | 7 |
| 9 | **Dynamic-frame mask from the build** (`.msk` → ROM/BRAM bitmap or frame list, generated by a Tcl/Python step) and a rule that masked frames are detected-and-reported, never rewritten. | The design's own LUT-RAM and the interconnect's SRL FIFO are the origin of every bus hang in the project (T:L2189–2194); a user design with LUT-RAM/SRL cannot be scrubbed safely today. | 1 week incl. flow. | Yes — scope statement on LUT-RAM/SRL. | 9 | 3= |
| 10 | **Golden store with SECDED** (built-in RAMB36 64/72 ECC or a soft Hamming) instead of byte parity + regenerate. | Removes the re-learn window in which an upset can be absorbed into the reference (observed 1/150 and 1/600, T:L1976, L2091–2093). | 3–5 days. | Yes — the "residual hazard" disappears or shrinks. | 10 | 9 |
| 11 | **Essential-bit-aware classification** (ignore vs alarm). The `.ebd` is ~10 Mbit for the scrubbed range, too large for on-chip BRAM on this part; do it in the PS from the event log (EBD in QSPI/DDR), as SEM does with external storage. | Availability: most upsets are in unused bits (UG116 DVF 5–10 %); a system that reprograms on every uncorrectable event wastes most of them. | 1 week on top of #4, #6. | No (new capability). | 12 | 10 |
| 12 | **Geometry-package generator** for other 7-series parts from the prjxray tile grid or a Vivado Tcl dump (the offline analysis already parses both, A:§1), validated against the measured Z7-10 map; then build for an XC7Z020. | The portability claim is currently one hand-measured part; the beam data are from a Z7-20. | 1 week + one build. | Yes — "7-series" instead of "XC7Z010". | 11 | 7= |
| 13 | **AXI-Lite register specification clean-up**: one function per register; no read-mux selects in CTRL[10:8]/bit 12; W1C status; version/ID/capability register; documented reset values. | The map is an accretion of test features (0x1C is syndrome, instrumentation word, live word or frame data depending on four control bits). A driver cannot be written against it. | 2–3 days + doc. | No. | 13 | 2= |
| 14 | **Run-time scan configuration**: region (column range), pause/priority classes, rate throttle. | Needed for PR coexistence and for prioritising critical regions; low value for the defence. | 1 week. | No. | 15 | 11 |
| 15 | **Formal properties** (ghdl-yosys + SymbiYosys on the handler/algorithm/arbiter): P1 the veto invariant of #1; P2 arbiter mutual exclusion and no grant change inside a burst; P3 every episode terminates within N cycles; P4 the golden store is written only during initialisation. | Three livelocks/hangs and one mis-correction were found by accident; the thesis's own moral is that checks which cannot fail are not tests. | 1–2 weeks; P1 alone 3 days. | Yes if P1 is proven — a claim with a proof. | 9= | 12 |
| 16 | **CI for the benches** (`sim/core_tb/run_matrix.sh`, injector bench, the A/B generics for parity/TMR/storm) on every push; archive logs. | Reproducibility; the A/B checks that discriminate (T:L2175–2181) stay discriminating. | 1 day. | No; supports "reproducible build". | 8= | 13 |
| 17 | **Vivado IP packaging** with constraints: IP-XACT, generics in the GUI, XDC with the ICAP-path pblock, `MAX_FANOUT` on the parity write bus, duplicated command adder (A:§7 items 10–13), production build without test logic as the default. | The fatal self-upset bits are single routing points that placement moves around; constraints are part of the product. | 3–5 days + re-measure. | Possibly — the self-upset rate changes. | 14 | 5= |
| 18 | **SEM-style command/monitor interface** (UART text or a small command register set: status, inject, query). | Familiarity for adopters; little research value. | 3–4 days. | No. | 16 | 14 |
| 19 | **User-BRAM content protection.** | Out of scope for a configuration scrubber; say so and point to BRAM ECC. | — | Scope statement only. | — | — |

**Top five for the defence**: #1, #3, #4, #2, #6. **Top five for an IP core**: #1, #2 (with #13), #4/#5, #9, #17.

---

## 4. Ten questions the committee will ask

| # | Question | Can the current thesis answer it? |
|---|---|---|
| 1 | What exactly is your contribution, given that the 2-D code was published by your group in 2019 and in IEEE TNS in 2022? | **No.** The TNS 2022 paper is not cited and no sentence separates code from implementation (§2.1). |
| 2 | Why not Xilinx SEM IP? Its enhanced repair already corrects adjacent double-bit errors, your "key finding" class. What do you correct that it does not, and at what cost? | **No.** One sentence on SEM, no numbers (§2.3). The data to answer exist: ≈ 1 % of upset frames at CERN, ≈ 0 at GSI, for ≈ 4–6× the logic and ≈ 6–13× the block RAM. |
| 3 | Your coverage is 99.8 %. Over what? What fraction of those events does plain ECC already fix? | **Partly.** The unit is stated once in FINDINGS, not in the thesis; the ECC-only figure is in FINDINGS §4, not in the thesis (§2.5). |
| 4 | Can your scrubber make things worse — write a wrong frame? | **Answers "no", which is wrong** (§2.6). After today it must answer "yes, in this case, here is the guard". |
| 5 | Your detector is the frame ECC. Which multi-bit patterns have a zero syndrome, how common are they in your data, and what happens to them? | **No.** One clause notes four adjacent bits gave "no capture" (T:L2018); no consequence is drawn. 23 of 45 static 4-bit frames at CERN are invisible (§2.5). |
| 6 | The scrubber is ~3,300 LUTs of unprotected fabric. What is its own failure rate and does it prevent more failures than it causes? | **No.** No FIT/cross-section analysis; the measured fatal fractions are contaminated (§2.7). |
| 7 | Which device, ion, LET, energy and fluence produced the data? How do they map to your part and to an operational environment? | **No.** No beam parameters in the thesis; the GSI device is mis-stated; no environment is named (§2.4). |
| 8 | Why S = 2? Why did you build S = 4, and what would S = 8 buy? Is the interleave matched to the physical layout? | **Partly.** The argument is qualitative (T:L804–822) and the S = 4 numbers rest on masked bits. The data contain the decisive evidence (pairs are (2k, 2k+1) only) but the thesis does not show it (§2.4 item 6). |
| 9 | Your design uses LUT-RAM and BRAM and sits next to an SRL FIFO. What does the scrubber do when an upset lands in a frame holding dynamic content, or in its own golden store? | **Partly.** The injector guard and the byte parity are described; corrector behaviour on dynamic frames is not; golden-store protection has bench evidence only (T:L2147). |
| 10 | Everything was measured on one board with an injector. What are the confidence intervals, and what would a beam test of this implementation be expected to show that injection cannot? | **Partly.** Limits are stated candidly in places (T:L2401–2409) but there are no intervals, no threats-to-validity section and no test plan (§2.8–2.9). |

Likely follow-ups: "what happens during partial reconfiguration?" (not addressed); "why is the supervisor a
host script?" (acknowledged, T:L2161); "which of your four hardening layers has silicon evidence?" (answered
honestly in the ledger, T:L2143–2163 — this is one of the thesis's strengths).

---

## 5. Priorities

### Before submission (text and offline work; no board needed unless marked)

1. **Remove statements that are now known to be false** (§2.11 table; the "no mis-correction" sentences; the
   four stale injector-limitation passages; the GSI device). Half a day. Non-negotiable.
2. **Rewrite the contribution list and add a real related-work section** (§2.1–2.2): cite TNS 2022; state
   "on-chip implementation of a published code" as the contribution; give SEM a paragraph and a table row
   with its repair/enhanced/replace modes and PG036 resource figures; position against refs 6, 7, 13, 14, 15.
   One to two days.
3. **Redo the coverage section** (§2.5): filter `masked_bit = 0`; report per frame, per multi-bit frame and
   per event; add ECC-only and enhanced-repair rows; add the detection-aware row; drop "100 %"; state the
   window; name both devices. All numbers are in Appendix A. One day.
4. **Write up the mis-correction** (§2.6) as a named, understood defect with its trigger conditions and the
   evidence level (one capture). If board time exists (2–3 days): implement the syndrome-consistency veto,
   rerun the c19 reproducer and the 655-event replay, and report before/after. If not: declare it.
5. **Add "Threats to validity" and a reliability estimate** (§2.7, §2.9), even first-order, with the inputs
   and their caveats listed. One to two days.
6. **Add confidence intervals** to every k/n in the results and conclusions (§2.8). Two hours.
7. **Fix the self-upset numbers**: state that the lists were mis-indexed, give prod 12 % and s4g64 7 % with
   intervals, test "not measured", per-used-mux rates from A:§6. If board time exists (1 day): rerun with
   corrected lists including the interconnect columns.
8. **Add the frame-pairing result** (§2.4 item 6) to Chapter 7: one figure, one paragraph. It is the best
   new evidence in the thesis's favour and costs an hour.
9. **Reconcile the resource figures** and state what each includes (core, wrapper, test logic, block design).
10. Optional but high value (2–3 days, [board]): SEM IP built on the same board, resources and latency
    side by side (§2.3 step 2).

### Declare honestly as future work

* Beam test of this implementation, with event logging (#4) and a PS supervisor (#6) in place first.
* Per-frame signature store (#2) and with it detection of ECC-invisible patterns.
* Hit-storm self-check on silicon (#3) if not done before submission; in-core handling of the write-less
  single-bit loop class.
* Supervisor in the PS; escalation to frame replace through PCAP (#6, #8).
* Dynamic-frame masking flow and user LUT-RAM/SRL support (#9); partial-reconfiguration coexistence.
* Golden-store SECDED (#10); silicon evidence for TMR and safe-state FSMs (currently bench-only/none).
* Portability: generator and a second part (#12); UltraScale is a different design.
* Self-vulnerability comparison against SEM IP on equal terms, and a placement study (several seeds).
* Formal proof of the write invariant (#15).

---

## Appendix A. Reproduction of the data figures quoted above

Everything tagged [V] in §2.3–2.5 comes from the script below, run read-only against the two upset
databases (`python3 audit_repro.py ~/Unipi/fpgaCern/temp`, about 20 s, standard library only). It is
reproduced here because the copy I ran lives in a session scratch directory that will not persist.
The syndrome function is the 7-series frame-ECC position code; it is checked in the script against two
syndromes that appear in the repo (word 24 bit 19 ↔ low twelve bits `0x653`, T:L1558; word 92 bit 27 ↔
`0x1EFB`, today's ILA capture) and against the silicon observation that mask `0xF000` raises no flag (F:§14.1).
For the ECC bits themselves (word 50, bits 12:0) the capture shows `0x1004`/`0x1002` for bits 2/1, which is
what the function returns.

```python
#!/usr/bin/env python3
"""audit_repro.py <dir holding CERN2018/ and GSI2019/> - stdlib only, read-only."""
import csv, sys
from collections import Counter, defaultdict
COLS = ("time_tag,time_tag2,readback_capture,is_angled,golden_bit_value,frame_address,frame_index,block_type,"
        "top_bot,row_address,column_address,minor_address,word_of_frame,bit_word,bit_frame,masked_bit,masked_frame,"
        "essential_bit,non_essential_frame,logic_block,specific_logic,specific_logic_2").split(',')
def syn(bits):                      # 7-series frame ECC syndrome of a set of flipped (word, bit)
    s = 0
    for w, b in bits:
        val = w * 32 + (0x1360 if w > 0x25 else 0x1340 if w > 6 else 0x1320)
        s ^= ((1 << b) | 0x1000) if (w == 50 and b < 13) else (val + b)   # word 50 [12:0] = the ECC bits
    return s & 0x1FFF
assert syn([(24, 19)]) == 0x1653 and syn([(92, 27)]) == 0x1EFB and syn([(10, b) for b in (12, 13, 14, 15)]) == 0
def run(tag, path, hdr, static):
    f = open(path, newline='')
    rows = [x for x in (csv.DictReader(f) if hdr else csv.DictReader(f, fieldnames=COLS)) if x['block_type'] == 'CLB']
    print('==', tag, 'static bits only' if static else 'all CLB records', '| CLB records', len(rows),
          '| masked_bit=1:', sum(x['masked_bit'] == '1' for x in rows),
          '| max frame_index', max(int(x['frame_index']) for x in rows), '| rows', sorted({x['row_address'] for x in rows}))
    gr = defaultdict(dict)
    for x in rows:
        if static and x['masked_bit'] != '0': continue
        g = (x['time_tag'], x['top_bot'], x['row_address'], x['column_address'])
        gr[g].setdefault(int(x['minor_address']), []).append((int(x['word_of_frame']), int(x['bit_word'])))
    frames = [b for fr in gr.values() for b in fr.values()]
    mult = Counter(len(b) for b in frames)
    two = [abs((b[0][0]*32+b[0][1]) - (b[1][0]*32+b[1][1])) for b in frames if len(b) == 2]
    print('  upset frames', len(frames), '| multiplicity', sorted(mult.items()),
          '| 2-bit frames:', len(two), 'adjacent:', sum(d == 1 for d in two), '>=40 apart:', sum(d >= 40 for d in two))
    for S in (1, 2, 4):
        cor = unc = inv = mb_cor = mb = 0
        for fr in gr.values():
            sub = defaultdict(list)
            for m, b in fr.items(): sub[m % S].append(b)
            for m, b in fr.items():
                ok = len(b) == 1 or sum(len(p) >= 2 for p in sub[m % S]) <= 1
                if not ok and len(sub[m % S]) == 2 and all(len(p) == 1 for p in sub[m % S]) and sub[m % S][0] == sub[m % S][1]: ok = True
                cor += ok; unc += (not ok)
                if len(b) >= 2: mb += 1; mb_cor += ok; inv += (syn(b) == 0)
        n = cor + unc
        print('  S=%d thesis rule: %.2f%% (%d uncorrected) | multi-bit frames only %.2f%% (%d/%d) | zero-syndrome frames %d'
              % (S, 100*cor/n, unc, 100*mb_cor/max(mb, 1), mb_cor, mb, inv))
    ev = Counter(); pair_par = Counter()
    for fr in gr.values():
        pts = {(m, w*32+b) for m, bl in fr.items() for w, b in bl}; seen = set()
        for (m, b) in pts:
            for db in range(-3, 4):
                if (m+1, b+db) in pts: pair_par[m % 2] += 1
        for p in pts:
            if p in seen: continue
            st = [p]; seen.add(p); comp = []
            while st:
                q = st.pop(); comp.append(q)
                for dm in (-1, 0, 1):
                    for db in (-1, 0, 1):
                        r = (q[0]+dm, q[1]+db)
                        if r in pts and r not in seen: seen.add(r); st.append(r)
            c = Counter(m for m, _ in comp); ev[(min(len(c), 3), min(max(c.values()), 2))] += 1
    n = sum(ev.values())
    print('  particle events', n, '| single cell', ev[(1, 1)], '| 2 frames x 1 bit', ev[(2, 1)],
          '| >=2 bits in a frame', sum(v for k, v in ev.items() if k[1] >= 2), '| >=3 frames', sum(v for k, v in ev.items() if k[0] >= 3))
    print('  adjacent-frame pairs (m, m+1): m even', pair_par[0], '| m odd', pair_par[1])
B = sys.argv[1].rstrip('/')
for static in (False, True):
    run('CERN 2018', B + '/CERN2018/CERN2018_UPSETS.csv', True, static)
    run('GSI 2019', B + '/GSI2019/GSI2019_UPSETS.csv', False, static)
```

Output (23/11/2026), abridged to the lines used in the text:

```
CERN 2018, all CLB records: 46812 records, masked_bit=1: 18064
  upset frames 32691 | 2-bit frames 780, adjacent 644, >=40 apart 132
  S=1 98.04% (641) | S=2 99.80% (66 uncorrected), multi-bit only 93.96% (1027/1093) | S=4 100% | zero-syndrome frames 93
  particle events 22233 | adjacent-frame pairs: m even 17328, m odd 2731
CERN 2018, static bits: upset frames 27553 | multiplicity 1:26615 2:730 3:161 4:45 5:2
  2-bit frames 730, adjacent 630, >=40 apart 96
  S=1 98.01% (549) | S=2 99.99% (2 uncorrected), multi-bit only 99.79% (936/938) | S=4 100% | zero-syndrome frames 23 (all 4-bit)
  particle events 18517 | single cell 9230 | 2 frames x 1 bit 8698 | >=2 bits in a frame 588 | >=3 frames 1
  adjacent-frame pairs (m, m+1): m even 10542 | m odd 1
GSI 2019, all CLB records: 7337 records, masked_bit=1: 1384, rows 0-5
  upset frames 7101 | 2-bit frames 103, adjacent 2, >=40 apart 99 | S=2 100% | zero-syndrome frames 2
GSI 2019, static bits: upset frames 5857 | particle events 5825 | 2 frames x 1 bit 125 | >=2 bits in a frame 2
  adjacent-frame pairs: m even 128 | m odd 0
```

Further figures from one-off runs of the same kind (not in the script): over all block types the CERN file
has frame index ≤ 10,006, rows {0,1}, columns 0–73, 922 captures, median interval 40.8 s; the GSI file has
frame index ≤ 32,965, rows 0–5, columns 0–107, 101 captures (92 with CLB records), median interval 13.1 s,
no header row, and integer codes 4–16 / 0–9 in the `readback_capture` / `is_angled` columns. CERN CLB bit
sites seen in more than one capture: 112 of 46,700 (no accumulation). Masked CLB records sit in minors
31–35 only; columns 62/66/63 hold 3,769/3,640/3,536 of them; the largest static column count is 879.
Frames touching the ECC bits of word 50: 108 of 32,691 (CERN), 37 of 7,101 (GSI). Column-windows in which an
ECC-invisible frame shares an S = 2 subgroup with a visible errored frame: 33 (CERN, all records), 0 (static).
Bit-coverage of the thesis rule at S = 2 over all CERN records: 73.1 % (12,589 bits in the 66 uncorrected
frames). Detection-aware frame coverage (zero-syndrome frames counted as not corrected): CERN all 99.69 %
(S = 2) / 99.72 % (S = 4); CERN static 99.91 % / 99.92 %; GSI 99.97 %.

The ILA evidence of §2.6: `python3 vivado/ila14_events.py campaign/2026-11-23_ila/20_hunt_noguard_events_i1.csv 140`
(read-only) prints the event sequence quoted there; the host-side verdict is in
`campaign/2026-11-23_ila/20_hunt_noguard_events.log`.

Confidence intervals of §2.8: exact binomial, bisection on the binomial CDF, α = 0.05 two-sided.

## Appendix B. What I did not verify

* The RTL was not audited. Statements about what the handler/algorithm do rest on the capture, on the state
  comments in `algorithm_state_machine.vhd` (FETCH/CHECK_PARITY/SCAN paths) and on the repo documents.
  In particular, whether a parity mismatch without an ECC flag raises any event was not established.
* The GSI device identity is inferred from the frame count; the TNS 2021 paper was not opened.
* Papers marked † in §2.2 are described from prior knowledge; the TNS 2022 paper is described from its
  indexed abstract only. The DOIs of thesis-cited works (RADECS 2019, Rao 2014, Ebrahimi 2016, Berg 2008,
  Herrera-Alzu 2013, Heiner 2009) are quoted from the thesis bibliography and were not re-resolved.
* SEM IP figures are from the PG036 v4.1 web pages fetched today (Resource Utilization, Solution
  Reliability, Error Correction Method, Features). SEM IP was not built or run.
* The first-order reliability ratios of §2.7 are illustrative; every input has a stated defect.
* Nothing was run on the board, nothing was built, no file other than this one was written in the repo.
