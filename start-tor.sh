#!/usr/bin/env bash
# start-tor.sh — lance le pool de noeuds Tor (ports 9050..) en tant que tornode.
set -uo pipefail
N=${N:-4}; BASE=9050
DIR=/var/lib/torpool; RUN=$DIR/run; LOG=$DIR/logs; DATA=$DIR/data
TORNODE_UID=$(id -u tornode 2>/dev/null) || TORNODE_UID=""
TORNODE_GID=$(id -g tornode 2>/dev/null) || TORNODE_GID=""
b=$'\e[1m'; g=$'\e[32m'; r=$'\e[31m'; y=$'\e[33m'; z=$'\e[0m'
die(){ printf '%s[x]%s %s\n' "$r" "$z" "$*" >&2; exit 1; }

# privileges : pkexec (popup polkit, une seule fois). Si sudo -n marche deja,
# on l'utilise. Le nombre de noeuds prets redescend via un fichier d'etat.
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  command -v tor >/dev/null 2>&1 || die "tor manquant"
  SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
  # la partie root ecrit sur stdout ; on recupere le compte de noeuds prets
  # (pas de fichier /tmp partage : fs.protected_regular=1 bloque l'ecriture
  # root dans un fichier possede par l'utilisateur dans /tmp).
  UDIR="$HOME/.local/share/torpool"
  OWNER_UID=$(id -u); OWNER_GID=$(id -g)
  if sudo -n true 2>/dev/null; then
    OUT=$(sudo -n env N="$N" BASE="$BASE" UDIR="$UDIR" OWNER_UID="$OWNER_UID" OWNER_GID="$OWNER_GID" bash "$SELF")
  else
    command -v pkexec >/dev/null 2>&1 || die "pkexec manquant (polkit)"
    OUT=$(pkexec --user root env N="$N" BASE="$BASE" UDIR="$UDIR" OWNER_UID="$OWNER_UID" OWNER_GID="$OWNER_GID" bash "$SELF")
  fi
  rc=$?
  printf '%s\n' "$OUT" | grep -v '^UP=' || true
  [[ $rc -eq 0 ]] || exit $rc
  UP=$(printf '%s\n' "$OUT" | sed -n 's/^UP=//p' | tail -1)
  UP=${UP:-0}
  (( UP > 0 )) && printf '%s[+]%s pool prêt %d/%d\n' "$g" "$z" "$UP" "$N" \
               || { printf '%s[!]%s pool partiel 0/%d\n' "$y" "$z" "$N"; exit 1; }
  echo "  ports : 127.0.0.1:$BASE → $((BASE+N-1))"
  exit 0
fi

# --- on est root ---
command -v tor >/dev/null 2>&1 || die "tor manquant"
[[ -n $TORNODE_UID ]] || die "utilisateur tornode absent (sudo useradd -r -s /usr/sbin/nologin tornode)"
install -d -o tornode -g tornode -m 750 "$DIR" "$LOG"
install -d -o tornode -g tornode -m 700 "$RUN" "$DATA"

# lance une commande en tornode : setpriv evite sudo (qui pend quand stdin
# est un socket) et permet d'ecrire le pid correctement.
as_node(){ setpriv --reuid="$TORNODE_UID" --regid="$TORNODE_GID" --init-groups -- "$@"; }

# chemin de tor : /usr/bin/tor (root) même si tornode n'a pas le PATH
TOR_BIN=$(command -v tor)

start_node() {
  local p=$1 c=$2 d="$DATA/$1"
  as_node install -d -m 700 "$d"
  as_node tee "$d/torrc" >/dev/null <<EOF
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
  # setsid : noeud detache de la session du terminal (Ctrl-C ne le tue pas).
  # </dev/null indispensable : sudo/setsid ne doivent pas heriter du socket du terminal.
  # --fork : setsid detache un petit job (ppid 1) qui rend la main tout de suite.
  # Le pid du job ($$) n'est pas celui de tor (le --fork cree un enfant) : on
  # ecrit donc $PPID (le pid de setsid lui-meme, qui devient tor par exec).
  as_node /bin/sh -c 'echo $PPID > "$2"; exec /usr/bin/setsid --fork "$3" -f "$1" </dev/null >/dev/null 2>&1' _ "$d/torrc" "$RUN/$p.pid" "$TOR_BIN" </dev/null >/dev/null 2>&1
}

printf '%s[*]%s démarrage de %d noeuds...\n' "$b" "$z" "$N"
for i in $(seq 1 "$N"); do
  p=$((BASE+i-1)); c=$((p+1000))
  if [[ -f "$RUN/$p.pid" ]] && as_node kill -0 "$(cat "$RUN/$p.pid")" 2>/dev/null; then continue; fi
  start_node "$p" "$c"
done

printf '%s[*]%s bootstrap (max 150s)...\n' "$b" "$z"
dl=$((SECONDS+150)); up=0
while (( SECONDS < dl )); do
  up=0
  for i in $(seq 1 "$N"); do
    as_node grep -q 'Bootstrapped 100%' "$LOG/$((BASE+i-1)).log" 2>/dev/null && up=$((up+1))
  done
  (( up >= N )) && break
  sleep 1
done

# pool.txt : liste lue par tor-shell.sh (3 colonnes : socks5h 127.0.0.1 port).
# Le dossier /var/lib/torpool est en 750 tornode : l'utilisateur ne peut pas y
# lire. On ecrit donc la liste dans SON dossier ~/.local/share/torpool (l'endroit
# que tor-shell.sh attendait deja) ; pour root on garde aussi $DIR/pool.txt.
as_node sh -c ": > '$DIR/pool.txt' && chmod 644 '$DIR/pool.txt'"
for i in $(seq 1 "$N"); do
  printf 'socks5h 127.0.0.1 %d\n' "$((BASE+i-1))" | as_node tee -a "$DIR/pool.txt" >/dev/null
done
# copie lisible cote utilisateur (owner = utilisateur qui a lance pkexec)
UDIR="${UDIR:-}"
if [[ -n $UDIR ]]; then
  install -d -m 700 "$UDIR" && cp "$DIR/pool.txt" "$UDIR/pool.txt" && chmod 600 "$UDIR/pool.txt"
  chown -R "${OWNER_UID:-0}":"${OWNER_GID:-0}" "$UDIR" 2>/dev/null || true
fi

printf 'UP=%d\n' "$up"
(( up >= N )) && printf '%s[+]%s noeuds prets %d/%d\n' "$g" "$z" "$up" "$N" \
              || printf '%s[!]%s noeuds prets %d/%d\n' "$y" "$z" "$up" "$N"
