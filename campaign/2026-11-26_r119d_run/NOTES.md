# NOTES - r119d run (append-only; supervisor / human checks, see SUPERVISOR_GUIDE.md section 5)

- 2026-11-26 12:18 (resuming session): launched after Stage 3 passed (commit 7271ae5). First resume.sh failed: steplogs/ and state/ did not exist (not in git); created them, relaunched 12:15:15 (driver pid 661027). S1 healthy at 12:18: 26 rows, 21 PASS / 2 CTRL_OK / 2 SHAM_OK / 1 REFUSED, ~5-6 s/row, canary PASS, load ~6.
