#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
NAME=mtg-proxy
IMAGE=nineseconds/mtg:2
[[ $EUID == 0 ]] || { echo '请使用 root 运行'; exit 1; }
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
 if exists; then echo '已有代理，保留现有配置'; link; return; fi
 apt-get update
 apt-get install -y docker.io curl ca-certificates vnstat nload htop
 systemctl enable --now docker vnstat
 local port domain secret
 read -rp '代理端口 [443]: ' port; port=${port:-443}
 [[ $port =~ ^[0-9]{1,5}$ ]] && ((10#$port >= 1 && 10#$port <= 65535)) || { echo '端口无效'; return 1; }
 if ss -H -lnt "sport = :$port" | grep -q .; then echo '端口已占用'; return 1; fi
 read -rp 'Fake TLS 域名 [www.microsoft.com]: ' domain; domain=${domain:-www.microsoft.com}
 [[ $domain =~ ^[A-Za-z0-9.-]+$ ]] || { echo '域名无效'; return 1; }
 docker pull "$IMAGE"
 secret=$(docker run --rm "$IMAGE" generate-secret --hex "$domain")
 [[ $secret =~ ^ee[0-9a-fA-F]+$ ]] || { echo '密钥生成失败'; return 1; }
 docker run -d --name "$NAME" --restart=always --ulimit nofile=65536:65536 --log-opt max-size=10m --log-opt max-file=3 -p "$port:3128" "$IMAGE" simple-run 0.0.0.0:3128 "$secret"
 bbr || echo 'BBR 优化失败，可稍后重试'
 sleep 2
 docker ps --filter "name=^/${NAME}$"
 link
 echo "请在服务商防火墙放行 TCP $port，并使用 Telegram 测试连接。"
}
if [[ ${1:-} == --install ]]; then setup; exit; fi
while true; do
 printf '\n=== TG 代理管理系统 ===\n1. 安装代理\n2. 查看链接\n3. 查看状态\n4. 重启\n5. 停止\n6. 启动\n7. BBR 优化\n8. 安装监控工具\n9. 实时带宽\n10. 每日流量\n11. 每月流量\n12. 查看日志\n13. 卸载代理\n0. 退出\n'
 read -rp '请选择: ' choice || exit 0
 case $choice in
 1) (set -e; setup) ;;
 2) link || echo '无法获取链接';;
 3) docker ps -a --filter "name=^/${NAME}$" || true;;
 4) docker restart "$NAME" || true;;
 5) docker stop "$NAME" || true;;
 6) docker start "$NAME" || true;;
 7) bbr || echo 'BBR 配置失败';;
 8) apt-get update && apt-get install -y vnstat nload htop && systemctl enable --now vnstat || true;;
 9) nload || true;;
 10) vnstat -d || true;;
 11) vnstat -m || true;;
 12) docker logs --tail 50 "$NAME" || true;;
 13) read -rp '确认删除代理？输入 YES: ' confirm; if [[ $confirm == YES ]]; then docker rm -f "$NAME" || true; fi;;
 0) exit 0;;
 *) echo '无效选项';;
 esac
done
