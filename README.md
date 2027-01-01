# Proxy-pool-tor-

## Installation des scripts root

Les scripts lancés en root doivent être des copies possédées par root dans
`/usr/local/bin` (mode 755). Les scripts du projet appellent ces copies via
`pkexec` et refusent une exécution root depuis le dossier du projet.

Depuis ce dossier, après toute modification :

```bash
pkexec --user root bash -c '
  for f in start-tor.sh stop-tor.sh guard-on.sh guard-off.sh tor-shell.sh; do
    install -o root -g root -m 755 "$f" "/usr/local/bin/$f"
  done'
```

## Notes

- `/var/lib/torpool` appartient à `root:tornode` (750). Seuls `run/` et `data/` appartiennent à `tornode` (700).
- `stop-tor.sh` conserve `data/` (relais de garde et consensus réutilisés au redémarrage).
- `guard-on.sh` coupe aussi le DNS (UDP/TCP 53) hors `tornode` et le trafic `forward` (Docker, VM).
- `tor-shell.sh` utilise un dossier temporaire privé créé par `mktemp -d` et l'efface à la sortie.
- Limite connue de `tor-shell.sh` : proxychains ne couvre que le TCP (et le DNS via `proxy_dns`). Les binaires statiques (souvent en Go), l'UDP et `ping` ne passent pas par Tor ; avec le guard armé, ils sont bloqués.
