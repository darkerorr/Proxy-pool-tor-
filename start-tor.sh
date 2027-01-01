#!/usr/bin/env bash
# start-tor.sh — lance le pool de noeuds Tor (ports 9050..) en tant que tornode.
set -uo pipefail
N=${N:-4}; BASE=${BASE:-9050}
[[ $N =~ ^[1-9][0-9]?$ && $BASE =~ ^[1-9][0-9]{3}$ ]] || { echo "N ou BASE invalide" >&2; exit 1; }
(( BASE + N - 1 <= 65535 )) || { echo "N ou BASE invalide" >&2; exit 1; }
DIR=/var/lib/torpool; RUN=$DIR/run; DATA=$DIR/data
TORNODE_UID=$(id -u tornode 2>/dev/null) || TORNODE_UID=""
TORNODE_GID=$(id -g tornode 2>/dev/null) || TORNODE_GID=""
b=$'\e[1m'; g=$'\e[32m'; r=$'\e[31m'; y=$'\e[33m'; z=$'\e[0m'
die(){ printf '%s[x]%s %s\n' "$r" "$z" "$*" >&2; exit 1; }

# privileges : pkexec (popup polkit, une seule fois). Si sudo -n marche deja,
# on l'utilise. Le nombre de noeuds prets redescend via un fichier d'etat.
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  command -v tor >/dev/null 2>&1 || die "tor manquant"
  # la partie root doit toujours etre la copie root:root de /usr/local/bin,
  # jamais le script du projet modifiable par l'utilisateur.
  TARGET=/usr/local/bin/start-tor.sh
  [[ -f $TARGET && $(stat -c '%u:%a' "$TARGET" 2>/dev/null) == 0:755 ]] \
    || die "scripts root non installés dans /usr/local/bin (propriétaire root, mode 755)"
  if sudo -n true 2>/dev/null; then
    OUT=$(sudo -n env N="$N" BASE="$BASE" bash "$TARGET")
  else
    command -v pkexec >/dev/null 2>&1 || die "pkexec manquant (polkit)"
    OUT=$(pkexec --user root env N="$N" BASE="$BASE" bash "$TARGET")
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
[[ $(stat -c %u "$0" 2>/dev/null) == 0 ]] \
  || die "exécution root refusée : installer les scripts dans /usr/local/bin (propriétaire root)"
command -v tor >/dev/null 2>&1 || die "tor manquant"
[[ -n $TORNODE_UID && -n $TORNODE_GID ]] || die "utilisateur tornode absent (sudo useradd -r -s /usr/sbin/nologin tornode)"
# $DIR appartient a root : tornode ne peut pas y remplacer des fichiers/dossiers.
install -d -o root -g "$TORNODE_GID" -m 750 "$DIR"
chown 0:"$TORNODE_GID" "$DIR"; chmod 750 "$DIR"
# nettoyage sur : ne jamais suivre un ancien lien symbolique cree par tornode
rm -f -- "$DIR/launch-node.sh" "$DIR/node-status.sh" "$DIR/pool.txt"
if [[ -L $DIR/logs ]]; then
  rm -f -- "$DIR/logs"
elif [[ -d $DIR/logs ]]; then
  rm -f -- "$DIR"/logs/*.log 2>/dev/null
  rmdir "$DIR/logs" 2>/dev/null || true
fi
for d in "$RUN" "$DATA"; do
  if [[ -L $d || ( -e $d && ! -d $d ) ]]; then rm -f -- "$d"; fi
  install -d -o "$TORNODE_UID" -g "$TORNODE_GID" -m 700 "$d"
  chown "$TORNODE_UID:$TORNODE_GID" "$d"; chmod 700 "$d"
done

# lance une commande en tornode : setpriv evite sudo (qui pend quand stdin
# est un socket).
as_node(){ setpriv --reuid="$TORNODE_UID" --regid="$TORNODE_GID" --init-groups -- "$@"; }

# chemin de tor : /usr/bin/tor (root) même si tornode n'a pas le PATH
TOR_BIN=$(command -v tor)

# lanceur : setsid --fork cree un enfant ; cet enfant (sh) ecrit SON pid puis
# devient tor par exec. Le pid ecrit est donc bien celui de tor.
NODE_LAUNCH=$DIR/launch-node.sh
cat > "$NODE_LAUNCH" <<'EOS'
#!/bin/sh
# usage: launch-node.sh <pidfile> <tor_bin> <torrc>
exec setsid --fork /bin/sh -c 'umask 077; echo $$ > "$1"; exec "$2" -f "$3"' _ "$1" "$2" "$3" </dev/null >/dev/null 2>&1
EOS
chown 0:"$TORNODE_GID" "$NODE_LAUNCH"; chmod 750 "$NODE_LAUNCH"

# verification d'etat sans journal : interroge le ControlPort (cookie auth).
NODE_STATUS=$DIR/node-status.sh
cat > "$NODE_STATUS" <<'EOS'
#!/bin/bash
# usage: node-status.sh <control_port> <cookie_file>
port=$1; cookie=$2
[[ -r $cookie ]] || exit 1
hex=$(od -An -tx1 -v "$cookie" 2>/dev/null | tr -d ' \n') || exit 1
[[ -n $hex ]] || exit 1
exec 3<>/dev/tcp/127.0.0.1/"$port" 2>/dev/null || exit 1
printf 'AUTHENTICATE %s\r\nGETINFO status/bootstrap-phase\r\nQUIT\r\n' "$hex" >&3 || exit 1
found=0
while IFS= read -r -t 2 line <&3; do
  case $line in *PROGRESS=100*) found=1; break;; esac
done
(( found == 1 ))
EOS
chown 0:"$TORNODE_GID" "$NODE_STATUS"; chmod 750 "$NODE_STATUS"

start_node() {
  local p=$1 c=$2 d="$DATA/$1"
  as_node install -d -m 700 "$d"
  # torrc en 600 (umask 077) ; pas de Log fichier : stdout/stderr -> /dev/null.
  # NewCircuitPeriod/MaxCircuitDirtiness = valeurs par defaut de Tor (coherentes).
  as_node sh -c 'umask 077; cat > "$1"' _ "$d/torrc" <<EOF
SocksPort 127.0.0.1:$p IsolateSOCKSAuth
ControlPort 127.0.0.1:$c
CookieAuthentication 1
CookieAuthFile $d/control_auth_cookie
DataDirectory $d
ClientOnly 1
NewCircuitPeriod 30
MaxCircuitDirtiness 600
EOF
  # noeud detache de la session du terminal (Ctrl-C ne le tue pas).
  as_node "$NODE_LAUNCH" "$RUN/$p.pid" "$TOR_BIN" "$d/torrc" </dev/null >/dev/null 2>&1
}

node_alive() {
  local p=$1 d="$DATA/$1" pf="$RUN/$1.pid" pid
  [[ -f $pf && ! -L $pf && -r $pf ]] || return 1
  pid=$(cat "$pf" 2>/dev/null) || return 1
  [[ $pid =~ ^[0-9]+$ ]] || return 1
  [[ $(cat "/proc/$pid/comm" 2>/dev/null) == tor ]] || return 1
  cat "/proc/$pid/cmdline" 2>/dev/null | tr '\0' ' ' | grep -q -- "-f $d/torrc"
}

# un tor deja lance pour ce noeud mais dont le pid n'a pas ete note (ancien bug)
running_pid() {
  local d=$1 pid
  for pid in $(pgrep -u "$TORNODE_UID" -x tor 2>/dev/null); do
    if cat "/proc/$pid/cmdline" 2>/dev/null | tr '\0' ' ' | grep -q -- "-f $d/torrc"; then
      printf '%s\n' "$pid"; return 0
    fi
  done
  return 1
}

printf '%s[*]%s démarrage de %d noeuds...\n' "$b" "$z" "$N"
for i in $(seq 1 "$N"); do
  p=$((BASE+i-1)); c=$((p+1000)); d="$DATA/$p"
  if node_alive "$p"; then continue; fi
  if pid=$(running_pid "$d"); then
    as_node sh -c 'umask 077; echo "$1" > "$2"' _ "$pid" "$RUN/$p.pid"
    continue
  fi
  rm -f "$RUN/$p.pid"
  start_node "$p" "$c"
done

printf '%s[*]%s bootstrap (max 150s)...\n' "$b" "$z"
dl=$((SECONDS+150)); up=0
while (( SECONDS < dl )); do
  up=0
  for i in $(seq 1 "$N"); do
    p=$((BASE+i-1))
    as_node bash "$NODE_STATUS" "$((p+1000))" "$DATA/$p/control_auth_cookie" 2>/dev/null && up=$((up+1))
  done
  (( up >= N )) && break
  sleep 1
done

# pas de pool.txt : tor-shell.sh sonde directement les ports 9050..
printf 'UP=%d\n' "$up"
(( up >= N )) && printf '%s[+]%s noeuds prets %d/%d\n' "$g" "$z" "$up" "$N" \
              || printf '%s[!]%s noeuds prets %d/%d\n' "$y" "$z" "$up" "$N"
