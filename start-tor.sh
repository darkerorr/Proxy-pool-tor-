#!/usr/bin/env bash
set -uo pipefail
N=4; BASE=9050
DIR=/var/lib/torpool; RUN=$DIR/run; LOG=$DIR/logs; DATA=$DIR/data
b=$'\e[1m'; g=$'\e[32m'; r=$'\e[31m'; y=$'\e[33m'; z=$'\e[0m'
die(){ printf '%s[x]%s %s\n' "$r" "$z" "$*" >&2; exit 1; }

sudo -n true 2>/dev/null || die "sudo sans mot de passe requis : lance 'sudo -v' d'abord"
command -v tor >/dev/null || die "tor manquant"

printf '%s[*]%s démarrage de %d noeuds...\n' "$b" "$z" "$N"
for i in $(seq 1 "$N"); do
  p=$((BASE+i-1)); c=$((p+1000)); d="$DATA/$p"
  if [[ -f "$RUN/$p.pid" ]] && sudo kill -0 "$(sudo cat "$RUN/$p.pid")" 2>/dev/null; then continue; fi
  sudo install -d -o tornode -g tornode -m 700 "$d"
  sudo tee "$d/torrc" >/dev/null <<EOF
SocksPort 127.0.0.1:$p IsolateSOCKSAuth
ControlPort 127.0.0.1:$c
CookieAuthentication 1
CookieAuthFile $d/control_auth_cookie
DataDirectory $d
Log notice file $LOG/$p.log
ClientOnly 1
MaxCircuitDirtiness 60
NewCircuitPeriod 30
EOF
  sudo chown tornode:tornode "$d/torrc"
  sudo -u tornode -- bash -c 'echo $$ > "$1"; exec tor -f "$2"' _ "$RUN/$p.pid" "$d/torrc" &
done

printf '%s[*]%s bootstrap (max 150s)...\n' "$b" "$z"
dl=$((SECONDS+150)); up=0
while (( SECONDS < dl )); do
  up=0
  for i in $(seq 1 "$N"); do
    sudo grep -q 'Bootstrapped 100%' "$LOG/$((BASE+i-1)).log" 2>/dev/null && up=$((up+1))
  done
  (( up >= N )) && break
  sleep 1
done

sudo sh -c ": > $DIR/pool.txt; chmod 644 $DIR/pool.txt"
for i in $(seq 1 "$N"); do echo "socks5h 127.0.0.1 $((BASE+i-1))" | sudo tee -a "$DIR/pool.txt" >/dev/null; done

(( up >= N )) && printf '%s[+]%s pool prêt %d/%d\n' "$g" "$z" "$up" "$N" \
              || printf '%s[!]%s pool partiel %d/%d\n' "$y" "$z" "$up" "$N"
echo "  ports : 127.0.0.1:$BASE → $((BASE+N-1))"

