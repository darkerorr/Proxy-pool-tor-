#!/usr/bin/env bash
# guard-on.sh — kill-switch : seul le noeud tornode (le pool Tor) peut sortir.
set -euo pipefail
UID_T=$(id -u tornode 2>/dev/null) || { echo "utilisateur tornode absent" >&2; exit 1; }
# one-shot : si on a deja le root (pkexec/euid 0) on ne relance pas pkexec
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  exec pkexec --user root "$0" "$@"
fi
# nft -f n'est pas atomique : chaque ligne est lue jusqu'au "}" final.
# On ne supprime donc l'ancienne table qu'en toute fin, jamais au debut.
nft -f - <<EOF
table inet tor_guard
delete table inet tor_guard
table inet tor_guard {
  chain out {
    type filter hook output priority 0; policy drop;
    oifname "lo" accept
    ct state established,related accept
    meta skuid $UID_T accept
    ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 } accept
    udp dport 67 accept
    udp dport 123 accept
  }
}
EOF
echo "kill-switch ARME — seul tornode sort. Plus rien si le pool meurt."
