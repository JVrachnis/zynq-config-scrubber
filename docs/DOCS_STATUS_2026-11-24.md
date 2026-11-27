# Documentation status, 24/11/2026 (resumed run)

Resumes the documentation pass that was cut off on 23/11 (checkpoint commit 4d049a6, unreviewed).
Nothing was committed by this run; all changes are in the work tree. No RTL, no `vivado/` script,
no board. Evidence used: `campaign/2026-11-23_audit/*.md`, `campaign/2026-11-23_coverage/
{COVERAGE_V2,intervals,reliability}.md`, FINDINGS §20. Nothing from `campaign/2026-11-23_harness/`
is quoted anywhere.

## 1. Requirement x document matrix

F = found done at 4d049a6 (checked by diff and grep, not re-read in full); D = done in this run;
F+D = found partly done, completed here; n/a = not applicable.

| requirement | EN thesis | GR thesis | defence deck | TRM | FINDINGS | READMEs / notes |
|---|---|---|---|---|---|---|
| §20 audit + in-place "superseded" notes | n/a | n/a | n/a | n/a | F | F |
| no-mis-correction claims removed | F (to L2376) + D (rest); the phrase survives only as a quoted, retracted claim | F | F (quoted as "False") | F | n/a | F; D (SEM answer in `defense_notes.md` was false) |
| watchdog: bench only, absent from silicon | F + D (night section, conclusions) | F | F | F | F | F |
| replay withdrawn pending re-run | F + D ("Beam replay, continued", conclusions) | F | F | F | F | F |
| self-upset percentages re-qualified | F + D (night section: n = 200, test rows withdrawn) | F | F | F | F | F |
| latency wording | F + D (alarm times = script grid; s4g64 60/88) | F | F | F | F | F |
| audit section ("what does not hold") | **D** (`sec:audit`; was referenced but missing) | F | F | F (limits) | F | n/a |
| threats to validity | **D** (`sec:threats`; was referenced but missing) | F + D (4 bullets) | F + D | n/a | n/a | n/a |
| contributions list | F + D (item 9, pairing) | F + D (item 7) | n/a | n/a | n/a | n/a |
| related work + SEM table | F + D (v2 figures replace "about 300 frames") | F + D | F + D | n/a | n/a | D (notes) |
| bibliography | **D** (12 cited keys had no entry; 13 added, 4 corrected) | F + D (4 added, 1 corrected) | none | none | n/a | n/a |
| coverage v2 + baselines table | **D** (`sec:coverage2`, Table `tab:coverage2`) | **D** (`sec:gr_coverage2`) | **D** (new frame 24) | **D** (Rev. 1.15b, matrix notes) | **D** (§21) | **D** |
| break-even / reliability | **D** (Table `tab:breakeven`) | **D** | **D** | **D** | **D** (§21.6) | **D** |
| GSI device = XC7Z045/Z035 die | **D** | **D** | **D** | **D** | **D** (§21.5) | **D** |
| fixes "on unmerged branches, simulated only" | **D** | F + D | F + D | F + D | D (§21.9) | D (branch table was stale) |
| TRM register section, listings, generics, limits | n/a | n/a | n/a | F | n/a | n/a |
| PDF built 24/11 | D, 90 pp. | D, 36 pp. | D, 29 pp. | D, 49 pp. | n/a | n/a |

`gr_abstract.pdf` (1 page, included in the English thesis) was rebuilt with the coverage sentence.

## 2. Coverage v2 statements as written

Abstract (English; the Greek abstract carries the same sentence):

> Replayed through a bit-level model of the implemented correction algorithm, the static
> configuration upsets of the CERN 2018 heavy-ion campaign are corrected in 99.88 % of
> single-particle events at S = 2 (95 % interval 99.81-99.92 %) - 3.1 percentage points more than
> Frame-ECC repair alone and 0.7 more than a repair that also handles adjacent double-bit errors -
> while the remaining 0.12 % (four-bit patterns with a zero Frame-ECC syndrome) go undetected.
> Deeper interleave adds nothing on single-particle events, and the GSI 2019 data, from a larger
> device with almost no multi-bit frames, show no increment. A first-order estimate with soft
> inputs finds the second dimension a net gain over an ECC-only scrubber in a CERN-like environment
> (ratio of reconfigurations prevented to caused 3.9, range 1.2-19), not established against a
> SEM-class enhanced repair (1.03, range 0.29-7.7), and a net loss in a GSI-like one. These are
> model figures on another device's upset map, not a measured correction rate.

Every figure was checked against `COVERAGE_V2.md`, `intervals.md` and `reliability.md` on 24/11:
18,484 / 18,507 events (99.876 %, CI 99.814-99.921); ECC-only 17,916 (96.807 %); enhanced repair
18,357 (99.189 %); increments 568 (3.07 %, 2.83-3.33) and 127 (0.69 %, 0.57-0.82); 23 undetected;
818 / 635 / 0 of 841 multi-bit frames; GSI 5,822 / 5,824 / 5,824 of 5,824; pairing 9,148 : 0 (GSI
127 : 0); break-even 3.92 (1.20-19.4), 1.03 (0.29-7.73), S4G64 2.92 and 0.73, GSI-like 0.07.
The old headline (99.80 % / 100 %) now appears only where it is named as withdrawn or as the
record of Rev. 1.12 (TRM matrix column, marked superseded).

## 3. References

Verified on 24/11 against Crossref records (DOI resolved, title/authors/venue/year/pages read)
or the publisher's page. English thesis unless noted.

| key | status | note |
|---|---|---|
| vlagkoulis2022 | verified | TNS 69(4) 871-882, 12 authors; doi:10.1109/TNS.2022.3151977 (EN + GR) |
| stoddard2017 | verified | TNS 64(1) 497-503; doi:10.1109/TNS.2016.2636666 (EN + GR) |
| heiner2008 | verified | IEEE Aerospace 2008, pp. 1-10; doi:10.1109/AERO.2008.4526471 (EN + GR) |
| wirthlin2014 | verified | TNS 61(6) 3080-3087; doi:10.1109/TNS.2014.2366913 (EN + GR) |
| park2012 | verified | TVLSI 20(2) 248-256; doi:10.1109/TVLSI.2010.2095435 |
| giordano2017 | verified | TNS 64(9) 2497-2504; doi:10.1109/TNS.2017.2730960 |
| quinn2005 | verified | TNS 52(6) 2455-2461; doi:10.1109/TNS.2005.860742 |
| lee2015 | verified | TNS 62(6) 2563-2569; fourth author J. Draper added; doi:10.1109/TNS.2015.2498641 |
| lee2014 | verified | REDW 2014, pp. 1-5; doi:10.1109/REDW.2014.7004595 (EN + GR) |
| tambara2015 | verified | REDW 2015, pp. 1-6, 8 authors; doi:10.1109/REDW.2015.7336716 |
| tonfat2015 | verified, **pages omitted** | TNS 62(6), Dec 2015; doi:10.1109/TNS.2015.2489601. Crossref gives pages 3080-3087, identical to wirthlin2014: taken as a metadata error and left out. Check on IEEE Xplore (document 7348832) |
| ug116 | verified | AMD Device Reliability Report, rev. 10.22, Nov 2026 (EN + GR) |
| sem (PG036) | verified, entry corrected | v4.1, 1 Nov 2023, URL (EN + GR) |
| sefuw2023 | verified | SEFUW poster, ESTEC, 14-16 Mar 2023; indico event 439, contribution 7941 (EN + GR) |
| sefuw2020 | verified, entry corrected | the 2020 edition was postponed; now cited as an abstract for the scheduled workshop |
| radecs | verified | RADECS 2019, 13 authors; DOI added to the GR entry |
| ebrahimi2016 | **DOI was wrong, corrected** | pre-existing entry: 10.1109/TVLSI.2015.2416074 does not resolve; the paper is doi:10.1109/TVLSI.2015.2425653 (TVLSI 24(3) 932-943) |
| tns2021 | verified, author list completed | 16 authors; the entry stopped at the 12th with "and" |
| stoddard (FPL 2016), berg2008, herrera2013, heiner2009, rao2014 | verified | pre-existing; DOIs resolve to the cited works |

Removed: none. Not re-verified (pre-existing, untouched): asadi2005, wirthlin2015, carmichael2001,
garcia2019, kastriotou2020, ug470, ug953. Papers added on 23-24/11 are positioned by subject, not
by results (stated in the related-work section); only PG036, UG116 and the two SEFUW items were
read for the facts quoted from them (by the audits, on 23/11).

## 4. Build

`tectonic <file>.tex` in `docs/`, 24/11: no LaTeX error, no undefined reference or citation in
any of the four (checked in the logs and by searching the PDFs for "??").

| document | pages |
|---|---:|
| `scrubber_thesis.pdf` | 90 |
| `scrubber_thesis_gr.pdf` | 36 |
| `scrubber_defense.pdf` | 29 (new frame 24, "Coverage model v2") |
| `scrubber_technical_doc.pdf` | 49 |
| `gr_abstract.pdf` | 1 |

Overfull-box warnings remain (EN 55, TRM 48, GR 8, deck 2). Those in text added by this run are
under 7 pt; the large ones predate it (TRM listings up to 107 pt, EN tables up to 68 pt, one deck
table at L316, 47 pt). Not fixed.

## 5. Residual inconsistencies

* **First live-scan campaign**: the English thesis says one campaign of twelve injections; the
  Greek conclusions say "the first campaigns (two of twelve injections each)". Not resolved here.
* **Watchdog absence dated two ways**: "since 1 September 2026" (EN) and "from Rev. 1.8" (GR, TRM).
  Same fact if Rev. 1.8 is the 1 September build; not cross-checked.
* **Self-upset rates per essential bit**: the theses and `intervals.md` read the listed-bit rates
  as lower bounds; `reliability.md` section 2.3 says the true rate "can be higher or lower". The
  theses follow the audits; the reliability box (0.04-0.28) covers both readings.
* The Greek thesis is a condensed text (no data-analysis chapters, 13 references against 30); its
  related-work section points to the English one for the full comparison.
* `docs/defense_notes.md`: frames 21-24 of the deck still have no speaker notes, only the dated
  correction notes at the top; the body of the notes is the August-September text.
* `scrubber_report.tex` and the August-September `docs/*.md` working notes were not touched and
  still carry pre-audit statements (README marks them superseded).
* tonfat2015 page range (above).
* The Greek SEM table now says "20 block-RAM tiles", as the English one (it said 40 RAMB18).

## 6. What must change again after the silicon re-runs

1. Replay: every "withdrawn pending a re-run with landing checks" (EN abstract, `sec:selfupset`,
   `sec:night`, conclusions; GR same; deck frames 19, 21, 25; TRM key box and §Beam replay;
   README; FINDINGS §16.3 note) gets the new counts with their intervals, or stays withdrawn.
2. Fixes: "on unmerged branches, simulated only" in all four documents, README branch table and
   FINDINGS §21.9, once any of D1/D2/D3/D9 or the no-progress skip is merged, built and run. The
   watchdog statement ("absent from every bitstream") changes only for builds that contain the
   fix; the historical statement stays.
3. Mis-correction: "one capture, 1/42" and the model's "1 of 18,507 exposed" need the veto build's
   result beside them.
4. Independent readback: the threats bullet "no independent reference readback" and the sentence
   that the harness results are not reviewed (EN, GR, deck frame 22, TRM, README, vivado/README).
5. Self-upset rates with corrected lists (prod, s4g64, test) replace 12.0 % / 7.0 % and re-enter
   `reliability.py`; the break-even table and the abstract's ratios move with them.
6. Coverage: if a parity-mismatch trigger or a per-frame signature is added, the 23 undetected
   events and the "silent residue" sentences change; if SEM IP is built, the baseline row stops
   being a model.
7. TRM revision history needs a new row for the first fixed build; the configuration-matrix
   table keeps its Rev. 1.12 coverage column only as history.
