#!/usr/bin/env bash
set -uo pipefail
DIR=/var/lib/torpool; n=0
for f in "$DIR"/run/*.pid; do
  [[ -f $f ]] || continue
  pid=$(sudo cat "$f" 2>/dev/null) || continue
  sudo kill -TERM "$pid" 2>/dev/null && n=$((n+1))
  sudo rm -f "$f"
done
sleep 2
sudo pkill -KILL -u tornode tor 2>/dev/null
sudo rm -rf "$DIR/data"/* "$DIR/pool.txt"
echo "$n noeud(s) coupé(s)."
