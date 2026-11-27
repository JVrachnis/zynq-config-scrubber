#!/usr/bin/env bash
cd "$(dirname "$0")"
while pgrep -f s2_prod.sh > /dev/null || [ -e /tmp/board.lock ]; do sleep 10; done
./s1_sanity.sh > s1_sanity.out 2>&1
./s2_test.sh > s2_test.out 2>&1
