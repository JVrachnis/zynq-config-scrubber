#!/usr/bin/env bash
# resume the night from step index N (1-based line in night_steps.txt)
cd /home/jvra/Unipi/fpgaMaster/vivado
tail -n +${1:-1} night_steps.txt | while read name bit script args; do ./step.sh $name $bit $script $args; done
echo "=== NIGHT DONE $(date +%H:%M)" | tee -a /tmp/night.log
