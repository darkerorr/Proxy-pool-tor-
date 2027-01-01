#!/usr/bin/env bash
set -euo pipefail
UID_T=$(id -u tornode)
sudo nft -f - <<EOF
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
echo "kill-switch ARMÉ — seul tornode sort. Plus rien si le pool meurt."

