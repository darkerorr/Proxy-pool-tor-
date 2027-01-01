#!/usr/bin/env bash
sudo nft delete table inet tor_guard 2>/dev/null && echo "kill-switch levé" || echo "déjà levé"
