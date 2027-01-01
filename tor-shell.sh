#!/usr/bin/env bash
# tor-shell.sh — ouvre un shell dont TOUT le TCP sort par Tor
set -uo pipefail
BASE=${TOR_BASE:-9050}; N=${TOR_N:-4}
LIB="/usr/lib/libproxychains4.so"
g=$'\e[32m'; r=$'\e[31m'; z=$'\e[0m'
die(){ printf '%s[x]%s %s\n' "$r" "$z" "$*" >&2; exit 1; }
open(){ (exec 3<>/dev/tcp/127.0.0.1/"$1") 2>/dev/null; }

[[ -r "$LIB" ]] || die "libproxychains4.so absente : sudo pacman -S proxychains-ng"

# pas de fichier de liste (pool.txt) : on sonde directement les ports du pool.
PORT="${TOR_PORT:-}"
if [[ -z "$PORT" ]]; then
  for i in $(seq 1 "$N"); do
    p=$((BASE+i-1))
    open "$p" && { PORT=$p; break; }
  done
fi
[[ -n "$PORT" ]] || die "pool éteint : lance ./start-tor.sh"

# le shell tourne en utilisateur normal : conf chez soi, pas dans /var/lib
RT="${XDG_RUNTIME_DIR:-/tmp}"
CONF="$RT/tor-shell-$UID.conf"
(umask 077; cat > "$CONF") <<EOF
strict_chain
proxy_dns
remote_dns_subnet 224
tcp_read_time_out 15000
tcp_connect_time_out 8000
quiet_mode
localnet 127.0.0.0/255.0.0.0
localnet ::1/128
[ProxyList]
socks5 127.0.0.1 $PORT
EOF
chmod 600 "$CONF"

# verification discrete : une seule requete, via le proxy (--socks5-hostname),
# timeout court, et on continue même si elle echoue (pool partiel)
ip=$(curl -s -m 15 --socks5-hostname 127.0.0.1:"$PORT" https://check.torproject.org/api/ip 2>/dev/null || true)
printf '%s[+]%s sortie Tor : %s  (port %s)\n' "$g" "$z" "${ip:-indéterminée}" "$PORT"
printf '    exit pour quitter — sudo contourne Tor\n'

# prompt fish dans un fichier dedie, source par eval (string collect) :
# l'ancien --init-command multi-ligne avec parens non quotees cassait le parser
INIT="$RT/tor-shell-$UID.fish"
cat > "$INIT" <<'EOF'
function fish_prompt
  set_color green
  echo -n "[tor:$TOR_PORT] "
  set_color normal
  echo -n (prompt_pwd) "> "
end
EOF

export LD_PRELOAD="$LIB"
export PROXYCHAINS_CONF_FILE="$CONF"
export PROXYCHAINS_QUIET_MODE=1
export TOR_PORT="$PORT"
export TOR_SHELL=1

exec fish --no-config --init-command "eval (string collect < '$INIT'); function fish_greeting; end"
