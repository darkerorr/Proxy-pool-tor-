#!/usr/bin/env bash
# stop-tor.sh — arrete proprement les noeuds du pool (TERM puis KILL).
set -uo pipefail
DIR=/var/lib/torpool; n=0
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  # UDIR doit rester le dossier de l'utilisateur, calcule avant le pkexec
  SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
  exec pkexec --user root env UDIR="${XDG_DATA_HOME:-$HOME/.local/share}/torpool" bash "$SELF" "$@"
fi
UDIR="${UDIR:-}"
for f in "$DIR"/run/*.pid; do
  [[ -f $f ]] || continue
  pid=$(cat "$f" 2>/dev/null) || continue
  [[ -n $pid ]] || { rm -f "$f"; continue; }
  if kill -TERM "$pid" 2>/dev/null; then n=$((n+1)); fi
  rm -f "$f"
done
sleep 2
# les noeuds sont tous a tornode : si un noeud a echappe a son pid, on nettoie
pkill -KILL -u tornode -x tor 2>/dev/null
rm -rf "$DIR/data"/* "$DIR/pool.txt"
# cote utilisateur : plus rien ne doit trahir le pool (liste des ports)
[[ -n $UDIR ]] && rm -rf "$UDIR"
echo "$n noeud(s) coupé(s)."
