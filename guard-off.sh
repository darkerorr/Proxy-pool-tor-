#!/usr/bin/env bash
set -uo pipefail
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  exec pkexec --user root "$0" "$@"
fi
nft delete table inet tor_guard 2>/dev/null && echo "kill-switch levé" || echo "déjà levé"
