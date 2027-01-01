#!/usr/bin/env bash
# guard-on.sh — kill-switch : seul le noeud tornode (le pool Tor) peut sortir.
set -euo pipefail
UID_T=$(id -u tornode 2>/dev/null) || { echo "utilisateur tornode absent" >&2; exit 1; }
# one-shot : si on a deja le root (pkexec/euid 0) on ne relance pas pkexec
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  TARGET=/usr/local/bin/guard-on.sh
  [[ -f $TARGET && $(stat -c '%u:%a' "$TARGET" 2>/dev/null) == 0:755 ]] \
    || { echo "scripts root non installés dans /usr/local/bin (propriétaire root, mode 755)" >&2; exit 1; }
  exec pkexec --user root bash "$TARGET" "$@"
fi
[[ $(stat -c %u "$0" 2>/dev/null) == 0 ]] \
  || { echo "exécution root refusée : installer les scripts dans /usr/local/bin (propriétaire root)" >&2; exit 1; }
# nft -f charge tout le fichier dans une seule transaction atomique :
# la table n'est jamais absente entre la suppression et la recreation.
nft -f - <<EOF
table inet tor_guard
delete table inet tor_guard
table inet tor_guard {
  chain out {
    type filter hook output priority 0; policy drop;
    oifname "lo" accept
    meta skuid $UID_T accept
    udp dport 53 drop
    tcp dport 53 drop
    ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 } accept
    udp dport 67 accept
    udp dport 123 accept
  }
  chain filter_forward {
    type filter hook forward priority 0; policy drop;
  }
}
EOF
echo "kill-switch ARME — seul tornode sort. Plus rien si le pool meurt."
