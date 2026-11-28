#!/bin/bash
# s8sum.sh - tally of the step-8 PSUP rows: arm x AXI verdict, pin alarms per arm, fatal rows with their pin.
cd /home/jvra/Unipi/fpgaMaster-r120c/campaign/2026-11-28_r120c_fl
cat S8_sup_b*.log 2>/dev/null | grep -a "^PSUP,[0-9]" | sort -t, -k2,2n -u > /tmp/s8_psup.txt
echo "rows $(wc -l < /tmp/s8_psup.txt)"
awk -F, '{print $7, $8}' /tmp/s8_psup.txt | sort | uniq -c
echo "pin alarms by arm (field 11 = first pin):"; awk -F, '$11!="-"{print $7, $8, $11}' /tmp/s8_psup.txt | sort | uniq -c
echo "fatal / alarm rows:"; awk -F, '$8 ~ /DEAD|BLIND|UNHEALED|FP|VOID/ || $11!="-" {print $2,$3,"w"$4,"b"$5,$7,$8,"axi_ms="$10,"pin="$11,"pin_ms="$12, $0 ~ /sf_src=/ ? "" : ""}' /tmp/s8_psup.txt
grep -a -o "sf_src=[a-z-]*" /tmp/s8_psup.txt | sort | uniq -c
grep -a "^BLOCK" S8_sup_b*.log
