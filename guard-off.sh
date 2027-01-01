#!/usr/bin/env bash
set -uo pipefail
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  TARGET=/usr/local/bin/guard-off.sh
  [[ -f $TARGET && $(stat -c '%u:%a' "$TARGET" 2>/dev/null) == 0:755 ]] \
    || { echo "scripts root non installés dans /usr/local/bin (propriétaire root, mode 755)" >&2; exit 1; }
  exec pkexec --user root bash "$TARGET" "$@"
fi
[[ $(stat -c %u "$0" 2>/dev/null) == 0 ]] \
  || { echo "exécution root refusée : installer les scripts dans /usr/local/bin (propriétaire root)" >&2; exit 1; }
nft delete table inet tor_guard 2>/dev/null && echo "kill-switch levé" || echo "déjà levé"
