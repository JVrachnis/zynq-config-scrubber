# Project Review — What Is Still Missing (28 Aug 2026)

> **STATUS: historical audit snapshot (28 Aug 2026). Superseded — do not read the
> item list as the current state of the project.** It is kept because the audit
> itself, and what became of each item, is part of the record. Resolutions below
> are as of 1 Sep 2026.
>
> | # | Item | Outcome |
> |---|---|---|
> | 1 | ECC-aware injector rework | **Obsolete — the premise was wrong.** The injector already plants bit-exact patterns; syndrome XOR-accounting proved it and the invariant `0x0653` belonged to a scan-overrun artifact since fixed. Multi-bit 2-D correction is verified on silicon, not a design claim. |
> | 2 | Measured scan-pass time | **Done.** Hardware µs counter: correction 36 µs mid-column, 40 µs column-last; detection bounded by the sweep. TRM Diagnostics/Performance. |
> | 3 | Scrubber-core regression testbench | **Done.** `sim/core_tb/` — closed-loop ICAPE2 + configuration memory + Frame-ECC with silicon-calibrated timing; now also injects into the scrubber's *own* state (golden word, TMR copy, watchdog starvation). `./run_matrix.sh` runs the whole (S,G) matrix. |
> | 4 | Greek thesis parity | **Done.** 18 pp incl. the hardening chapter. |
> | 5 | Defense presentation | **Done.** 22 slides + `defense_notes.md` (speaker guide and Q&A). |
> | 6 | IEEE report figures | **Done.** |
> | 7 | UniPi formalities | **Still open — needs John.** Committee page, declaration of originality, student ID / registration number, current department template. |
> | 8 | PDF metadata | **Done.** |
> | 9 | README stale | **Done**, and the two claims it carried (injector cannot do multi-bit; 2-D correction rests on the design argument) are now explicitly withdrawn there. |
> | 10 | Repo is local-only | **Still open — needs John.** `git remote -v` is still empty; the single-copy risk stands (now ~8k lines of RTL, five documents and the campaign evidence). |
> | 11 | Empty `campaign/` | **Done.** Dated campaign logs, ILA capture CSVs and `FINDINGS.md` write-ups. |
> | 12 | Figure scripts / one-command doc build | **Done** (`docs/Makefile`). |
> | 13 | No LICENSE | **Still open — policy question for John.** |
> | 14 | fpgaCern provenance pointer | **Partly done** — README points at the repo; a pinned commit hash would finish it. |
>
> Work completed after this audit and not anticipated by it: parameterised 2-D
> geometry (G/S generics), four layers of self-hardening, and three further
> silicon defects — two latent races in the correction path and one introduced by
> the hardening itself (the watchdog that re-learned an injected upset as golden).
> See `campaign/2026-08-29_branch_hardening/FINDINGS.md` and thesis Ch. 14.

---


Systematic audit of the scrubber project across science, documents, repo, and formalities.
Items are ordered by how much they matter, with effort estimates.

## Errors found and fixed during this review
- **Methodology chapter contradicted the Results** (EN + GR theses): the "Fault injection"
  section still asserted the injector "commits a controlled bit-flip", which the Results
  chapter retracts. Rewritten honestly in both; EN methodology also gained the missing
  method descriptions (isolation via scan-pause; GHDL simulation methodology and the
  sim-vs-silicon inference).

## A. Science / engineering gaps
1. **ECC-aware injector rework** (the one open engineering item, ~0.5–2 days, uncertain).
   The ICAP frame write-back must produce a consistent frame ECC for parameter-controlled
   injection to work on silicon. Until then, multi-bit 2-D correction remains a
   design+simulation claim. Success criterion already defined: captured syndrome must track
   Word_pos/Fault_Word in the isolated-scan harness.
2. **Measured (not derived) scan-pass time** (~1 hour). The TRM's performance budget is
   cycle arithmetic; the scan counter + a host timer could measure the real pass period on
   silicon in one xsdb session.
3. **Scrubber-core regression testbench** (~1–2 days). Verification remains the inherited
   weakness: only the injector path has a self-checking TB (Appendix C). A scrubber_ip-level
   GHDL bench (scan → inject-model → detect → correct) would close the loop the 2021
   testbenches never did. Honest status is documented; the artifact itself is missing.

## B. Document gaps
4. **Greek thesis parity** (large, ~1–2 days). EN thesis: 21 chapters, 33 figures, 17 refs,
   57 pp. GR thesis: 10 chapters, 0 of the new figures, 13 pp. If the department requires
   Greek submission this is mandatory; the honest-results corrections ARE already in.
5. **Defense presentation** — does not exist. A thesis needs slides (~15–20: motivation,
   campaigns→patterns→design link, architecture, bring-up story, honest results, demo plan).
6. **IEEE report has zero figures** (~30 min). The 2-D geometry or pattern-atlas figure
   would lift it substantially.
7. **UniPi formalities needing John's input**: committee members page, declaration of
   originality, student ID / thesis registration number, and a check of the department's
   current template requirements. Placeholders can be added but the facts are John's.
8. **PDF metadata** (pdftitle/pdfauthor/pdfsubject) unset in all four documents (~15 min).

## C. Repository / reproducibility gaps
9. **README is stale** (~30 min): describes the 2021 recovery state; missing the 2026 work
   (scan driver, scan-pause, observability layer, injector findings), the document set,
   build instructions (rebuild_force.tcl, OOC reset gotcha), sim instructions
   (sim/injector_tb/build.sh), and the xsdb script inventory.
10. **Repo is local-only** — `git remote -v` is empty. One `git push` target (even a private
    GitHub/GitLab) removes the single-copy risk for 7k lines of RTL + 4 documents.
11. **`campaign/` directory is empty** — either populate with the campaign tcl scripts
    (currently under `vivado/`) or delete it.
12. **Figure scripts hardcode absolute paths** (`/home/jvra/...`, `/mnt/...`) — a small
    `docs/Makefile` (tectonic ×4 + python figs) would make the doc build one command.
13. **No LICENSE file** — matters only if the repo ever goes public; university/project
    policy applies.
14. **fpgaCern analysis repo is separate** — fine, but the thesis depends on its CSV
    artifacts; a pointer + commit hash in README would pin the provenance.

## D. Consciously accepted (not gaps)
- Register-access ICAP sequences unimplemented (documented as never-needed).
- syndrome_handler_OLD.vhd and waveform-only 2021 testbenches kept as history.
- UltraScale port out of scope (FRAME_ECC3 exposes less; documented).
- Radiation-beam re-validation of the completed scrubber: future work by nature.

## Suggested order
(2) measured scan time → (6) report figure → (8)+(9)+(11)+(12) repo/metadata sweep →
(5) defense slides → (1) ECC-aware injector → (4) Greek parity → (3) core testbench.
Items (7) and (10) need John (facts / a remote URL).
