#!/usr/bin/env bash
# run_arm.sh <ER|R> <steps...>   steps: LB LC LK LR   (resumable: LK skips events whose log exists;
# LB/LC/LR: env FIRST_<step>=n resumes sem_drive at row/event n). Lock is held by the caller (sem_h2h_agent).
. /tmp/semenv.sh; S=/home/jvra/Unipi/thesis-extras/sem-ip; cd $S
arm=$1; shift
export HBIT=$(ls $S/builds/SEM_${arm}_*/SEM_${arm}.bit)
P="$HOUT/progress_$arm.log"; touch $P
log() { echo "$(date '+%F %T') $*" | tee -a $P; }
for st in "$@"; do
  [ -e $HOUT/STOP ] && { log "STOP file"; exit 0; }
  case $st in
    LB) f=${FIRST_LB:-1}; log "START ${arm}_LB from $f"; harness/sem_drive.sh ${arm}_LB lists/SEM_${arm}_campaign_vectors_r119d_testB.tcl vec $f 204; log "END ${arm}_LB rc=$?";;
    LC) f=${FIRST_LC:-1}; log "START ${arm}_LC from $f"; harness/sem_drive.sh ${arm}_LC lists/SEM_${arm}_lastcol_x10.tcl events $f 70; log "END ${arm}_LC rc=$?";;
    LR) f=${FIRST_LR:-1}; log "START ${arm}_LR from $f"; harness/sem_drive.sh ${arm}_LR lists/SEM_${arm}_replay_events_S2_pne_r119d_test.tcl events $f ${LAST_LR:-300}; log "END ${arm}_LR rc=$?";;
    LK) log "START ${arm}_LK"
        for rep in 1 2 3; do
          python3 harness/sem_events.py lists/SEM_${arm}_capacity_events_r119d_test.tcl | while read i name ups; do
            n=${arm}_LK_rep${rep}_$name
            [ -e $HOUT/$n.log ] && grep -aq finished $HOUT/$n.log && continue
            [ -e $HOUT/$n.log ] && mv $HOUT/$n.log $HOUT/void/$n.log.$(date +%s)
            harness/sem_rb.sh $n - event $ups > /dev/null 2>&1 < /dev/null; log "$n rc=$?"
          done
        done; log "END ${arm}_LK";;
  esac
done
log "run_arm $arm $* done"
