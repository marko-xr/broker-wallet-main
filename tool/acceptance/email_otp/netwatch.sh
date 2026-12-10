#!/bin/zsh
# usage: netwatch.sh <simulator-udid> <out-file> [seconds=120]
# Polls every 0.2 s: TCP/UDP sockets of any process whose path is inside the test
# simulator's data dir. Expect only 127.0.0.1 / ::1 in column 5. A very short-lived
# connection can fall between two samples, so pair this with a scan of the built app.
U=$1; OUT=$2; END=$((SECONDS+${3:-120})); : > "$OUT"
while (( SECONDS < END )); do
  for p in $(pgrep -f "Devices/$U/.*Runner.app/Runner"); do
    lsof -nP -a -p $p -i 2>/dev/null | awk -v t=$(date +%H:%M:%S) 'NR>1{print t, $1, $2, $8, $9, $10}' >> $OUT
  done
  sleep 0.2
done
