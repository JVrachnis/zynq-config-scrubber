#!/usr/bin/env bash
cd "$(dirname "$0")"
while pgrep -f chain1.sh > /dev/null || [ -e /tmp/board.lock ]; do sleep 10; done
[ -e STOP ] && exit 0
./s45.sh > s45.out 2>&1
[ -e STOP ] && exit 0
./s4b.sh > s4b.out 2>&1
[ -e STOP ] && exit 0
P6_BUDGET=${P6_BUDGET:-2700} ./s6_sup.sh > s6_sup.out 2>&1
