# Proxy-pool-tor-

## Installation des scripts root

Les scripts lancés en root doivent être des copies possédées par root dans
`/usr/local/bin` (mode 755). Les scripts du projet appellent ces copies via
`pkexec` et refusent une exécution root depuis le dossier du projet.

Depuis ce dossier, après toute modification (chemins complets : `pkexec` change le dossier courant vers `/root`) :

```bash
pkexec --user root install -o root -g root -m 755 "$PWD"/{start-tor,stop-tor,guard-on,guard-off,tor-shell}.sh /usr/local/bin/
```

Pour que le kill-switch soit réarmé automatiquement au démarrage :

```bash
pkexec --user root bash -c '
  install -o root -g root -m 644 "$1/tor-guard.service" /etc/systemd/system/ &&
  systemctl daemon-reload &&
  systemctl enable tor-guard.service' _ "$PWD"
```

## Notes

- `/var/lib/torpool` appartient à `root:tornode` (750). Seuls `run/` et `data/` appartiennent à `tornode` (700).
- `stop-tor.sh` conserve `data/` (relais de garde et consensus réutilisés au redémarrage).
- `guard-on.sh` coupe le DNS (UDP/TCP 53), le réseau local (sauf DHCP UDP 67) et NTP (UDP 123) hors `tornode`, ainsi que le trafic `forward` (Docker, VM). Avec le guard armé, la synchronisation de l'heure et l'accès au réseau local ne passent plus : synchroniser l'heure et finir les accès locaux avant de l'armer.
- `tor-shell.sh` utilise un dossier temporaire privé créé par `mktemp -d` et l'efface à la sortie. Il refuse d'ouvrir le shell si `check.torproject.org` ne confirme pas `"IsTor":true`.
- Le service `tor-guard.service` (activé par la commande ci-dessus) réarme le kill-switch à chaque démarrage. Utiliser `./guard-off.sh` pour le lever.
- Limite connue de `tor-shell.sh` : proxychains ne couvre que le TCP (et le DNS via `proxy_dns`). Les binaires statiques (souvent en Go), l'UDP et `ping` ne passent pas par Tor ; avec le guard armé, ils sont bloqués.
