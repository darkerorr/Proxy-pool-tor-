#!/usr/bin/env bash
# stop-tor.sh — arrete proprement les noeuds du pool (TERM puis KILL).
set -uo pipefail
DIR=/var/lib/torpool; RUN=$DIR/run; DATA=$DIR/data
TORNODE_UID=$(id -u tornode 2>/dev/null) || TORNODE_UID=""
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  # UDIR doit rester le dossier de l'utilisateur, calcule avant le pkexec
  SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
  exec pkexec --user root env UDIR="${XDG_DATA_HOME:-$HOME/.local/share}/torpool" bash "$SELF" "$@"
fi
UDIR="${UDIR:-}"
n=0
declare -A seen=()

is_pool_tor() {
  local pid=$1
  [[ $pid =~ ^[0-9]+$ ]] || return 1
  [[ -n $TORNODE_UID && $(stat -c %u "/proc/$pid" 2>/dev/null) == "$TORNODE_UID" ]] || return 1
  [[ $(cat "/proc/$pid/comm" 2>/dev/null) == tor ]] || return 1
  cat "/proc/$pid/cmdline" 2>/dev/null | tr '\0' ' ' | grep -q -- "-f $DATA/"
}

term_pid() {
  local pid=$1
  [[ -n ${seen[$pid]:-} ]] && return 0
  seen[$pid]=1
  kill -TERM "$pid" 2>/dev/null && n=$((n+1))
}

# 1) par les fichiers pid (chemin normal)
for f in "$RUN"/*.pid; do
  [[ -f $f ]] || continue
  pid=$(cat "$f" 2>/dev/null) || pid=
  rm -f "$f"
  [[ $pid =~ ^[0-9]+$ ]] || continue
  is_pool_tor "$pid" && term_pid "$pid"
done

# 2) tout noeud tor de tornode encore vivant (pid absent ou fichier perime)
if [[ -n $TORNODE_UID ]]; then
  for pid in $(pgrep -u "$TORNODE_UID" -x tor 2>/dev/null); do
    is_pool_tor "$pid" && term_pid "$pid"
  done
fi

# attente de la sortie propre de Tor (max 5s), puis KILL en dernier recours
for _ in $(seq 1 10); do
  [[ -z $TORNODE_UID ]] && break
  pgrep -u "$TORNODE_UID" -x tor >/dev/null 2>&1 || break
  sleep 0.5
done
[[ -n $TORNODE_UID ]] && pkill -KILL -u "$TORNODE_UID" -x tor 2>/dev/null

# nettoyage complet : aucune trace lisible du pool
rm -rf "${DATA:?}"/* "$RUN"/* "$DIR/pool.txt" "$DIR/launch-node.sh" "$DIR/node-status.sh"
rm -f "$DIR"/logs/*.log 2>/dev/null; rmdir "$DIR/logs" 2>/dev/null || true
# cote utilisateur : plus rien ne doit trahir le pool (liste des ports)
[[ -n $UDIR ]] && rm -rf "$UDIR"
echo "$n noeud(s) coupé(s)."
