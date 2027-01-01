#!/usr/bin/env bash
# tor-shell.sh — ouvre un shell dont TOUT le TCP sort par Tor
set -uo pipefail
BASE=${TOR_BASE:-9050}; N=${TOR_N:-4}
[[ $N =~ ^[1-9][0-9]?$ && $BASE =~ ^[1-9][0-9]{3}$ ]] || { echo "N ou BASE invalide" >&2; exit 1; }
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

# dossier temporaire prive et imprevisible (mktemp -d, mode 700)
RT="${XDG_RUNTIME_DIR:-/tmp}"
[[ -d $RT && -w $RT ]] || RT=/tmp
WORK=$(mktemp -d "${RT%/}/tor-shell-$UID.XXXXXX") || die "impossible de créer un dossier temporaire"
cleanup(){ rm -rf -- "$WORK"; }
trap cleanup EXIT
CONF="$WORK/tor-shell.conf"
INIT="$WORK/tor-shell.fish"
if ! (umask 077; cat > "$CONF") <<EOF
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
then die "impossible d'écrire la configuration proxychains"; fi
chmod 600 "$CONF" || die "impossible de protéger la configuration proxychains"

# verification discrete : une seule requete, via le proxy (--socks5-hostname),
# timeout court. Sans confirmation "IsTor":true, on n'ouvre pas le shell.
ip=$(curl -s -m 15 --socks5-hostname 127.0.0.1:"$PORT" https://check.torproject.org/api/ip 2>/dev/null || true)
[[ $ip == *'"IsTor":true'* ]] || die "vérification Tor échouée (réponse : ${ip:-aucune})"
printf '%s[+]%s sortie Tor : %s  (port %s)\n' "$g" "$z" "$ip" "$PORT"
printf '    exit pour quitter — sudo contourne Tor\n'

# prompt fish dans un fichier dedie, source par eval (string collect) :
# l'ancien --init-command multi-ligne avec parens non quotees cassait le parser
if ! (umask 077; cat > "$INIT") <<'EOF'
function fish_prompt
  set_color green
  echo -n "[tor:$TOR_PORT] "
  set_color normal
  echo -n (prompt_pwd) "> "
end
EOF
then die "impossible d'écrire l'initialisation fish"; fi
chmod 600 "$INIT" || die "impossible de protéger l'initialisation fish"

# variables limitees au processus fish ; le dossier temporaire est efface a la sortie
LD_PRELOAD="$LIB" PROXYCHAINS_CONF_FILE="$CONF" PROXYCHAINS_QUIET_MODE=1 \
TOR_PORT="$PORT" TOR_SHELL=1 \
fish --no-config --init-command "eval (string collect < '$INIT'); function fish_greeting; end"
rc=$?
exit "$rc"
