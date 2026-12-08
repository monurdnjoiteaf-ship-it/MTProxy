#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
NAME=mtg-proxy
IMAGE=nineseconds/mtg:2
[[ $EUID == 0 ]] || { echo 'Run as root'; exit 1; }
# Copy the script before reading interactive input, including process substitution.
if [[ ${BASH_SOURCE[0]} != /usr/local/bin/tg ]]; then
  if [[ -f ${BASH_SOURCE[0]} ]]; then
    install -m 700 "${BASH_SOURCE[0]}" /usr/local/bin/tg
  else
    apt-get update
    apt-get install -y curl ca-certificates
    tmp=$(mktemp)
    curl -fsSL https://raw.githubusercontent.com/monurdnjoiteaf-ship-it/MTProxy/main/mtproxy.sh -o "$tmp"
    bash -n "$tmp"
    install -m 700 "$tmp" /usr/local/bin/tg
    rm -f "$tmp"
  fi
  exec /usr/local/bin/tg "$@"
fi
exists(){ command -v docker >/dev/null && docker container inspect "$NAME" >/dev/null 2>&1; }
link(){ local secret port ip; secret=$(docker inspect -f '{{index .Config.Cmd 2}}' "$NAME"); [[ $secret =~ ^ee[0-9a-fA-F]+$ ]] || { echo 'Invalid proxy secret'; return 1; }; port=$(docker port "$NAME" 3128/tcp | head -n1 | awk -F: '{print $NF}'); ip=$(curl -4fsS --max-time 15 https://api.ipify.org); printf '\nhttps://t.me/proxy?server=%s&port=%s&secret=%s\n' "$ip" "$port" "$secret"; }
bbr(){ modprobe tcp_bbr && printf 'net.core.default_qdisc=fq\nnet.ipv4.tcp_congestion_control=bbr\n' > /etc/sysctl.d/99-mtg-bbr.conf && sysctl -p /etc/sysctl.d/99-mtg-bbr.conf; }
setup(){
 if exists; then echo 'Existing proxy found; keeping configuration'; link; return; fi
 apt-get update
 apt-get install -y docker.io curl ca-certificates vnstat nload htop
 systemctl enable --now docker vnstat
 local port domain secret
 read -rp 'Proxy port [443]: ' port; port=${port:-443}
 [[ $port =~ ^[0-9]{1,5}$ ]] && ((10#$port >= 1 && 10#$port <= 65535)) || { echo 'Invalid port'; return 1; }
 if ss -H -lnt "sport = :$port" | grep -q .; then echo 'Port already in use'; return 1; fi
 read -rp 'Fake TLS domain [www.microsoft.com]: ' domain; domain=${domain:-www.microsoft.com}
 [[ $domain =~ ^[A-Za-z0-9.-]+$ ]] || { echo 'Invalid domain'; return 1; }
 docker pull "$IMAGE"
 secret=$(docker run --rm "$IMAGE" generate-secret --hex "$domain")
 [[ $secret =~ ^ee[0-9a-fA-F]+$ ]] || { echo 'Secret generation failed'; return 1; }
 docker run -d --name "$NAME" --restart=always --ulimit nofile=65536:65536 --log-opt max-size=10m --log-opt max-file=3 -p "$port:3128" "$IMAGE" simple-run 0.0.0.0:3128 "$secret"
 bbr || echo 'BBR optimization failed; retry later'
 sleep 2
 docker ps --filter "name=^/${NAME}$"
 link
 echo "Allow TCP $port in provider firewall and test in Telegram."
}
if [[ ${1:-} == --install ]]; then setup; exit; fi
while true; do
 printf '\n=== TG Proxy Manager ===\n1. Install proxy\n2. Show proxy link\n3. Show status\n4. Restart\n5. Stop\n6. Start\n7. BBR optimization\n8. Install monitoring tools\n9. Live bandwidth\n10. Daily traffic\n11. Monthly traffic\n12. Show logs\n13. Uninstall proxy\n0. Exit\n'
 read -rp 'Select option: ' choice || exit 0
 case $choice in
 1) (set -e; setup) ;;
 2) link || echo 'Unable to get link';;
 3) docker ps -a --filter "name=^/${NAME}$" || true;;
 4) docker restart "$NAME" || true;;
 5) docker stop "$NAME" || true;;
 6) docker start "$NAME" || true;;
 7) bbr || echo 'BBR configuration failed';;
 8) apt-get update && apt-get install -y vnstat nload htop && systemctl enable --now vnstat || true;;
 9) nload || true;;
 10) vnstat -d || true;;
 11) vnstat -m || true;;
 12) docker logs --tail 50 "$NAME" || true;;
 13) read -rp 'Confirm removal? Type YES: ' confirm; if [[ $confirm == YES ]]; then docker rm -f "$NAME" || true; fi;;
 0) exit 0;;
 *) echo 'Invalid option';;
 esac
done
