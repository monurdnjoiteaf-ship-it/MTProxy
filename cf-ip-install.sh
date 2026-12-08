#!/bin/bash
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run as root"; exit 1; }
command -v python3 >/dev/null
command -v curl >/dev/null
cat > /usr/local/bin/cf-ip-update.sh <<'EOF'
#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d /root/cf-ip.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
for v in 4 6; do
 curl -fsSL --retry 3 --max-time 60 "https://www.cloudflare.com/ips-v$v" -o "$tmp/v$v"
done
python3 - "$tmp" <<'PY'
import ipaddress, pathlib, sys
p=pathlib.Path(sys.argv[1])
for v in (4,6):
 f=p/f'v{v}'
 a=[ipaddress.ip_network(x) for x in f.read_text().split()]
 if not a or any(x.version!=v or not x.is_global or x.prefixlen==0 for x in a):
  raise ValueError('Invalid Cloudflare list')
 f.write_text(''.join(str(x)+'\n' for x in a))
 print(f'IPv{v}: {len(a)} networks')
PY
for v in 4 6; do
 chmod 644 "$tmp/v$v"
 mv -f "$tmp/v$v" "/root/cf-ipv$v.txt"
done
echo "Cloudflare IP update successful"
EOF
chmod 755 /usr/local/bin/cf-ip-update.sh
/usr/local/bin/cf-ip-update.sh
cat > /etc/systemd/system/cf-ip-update.service <<'EOF'
[Unit]
Description=Cloudflare IP list update
Wants=network-online.target
After=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/bin/cf-ip-update.sh
EOF
cat > /etc/systemd/system/cf-ip-update.timer <<'EOF'
[Unit]
Description=Daily Cloudflare IP list update
[Timer]
OnCalendar=*-*-* 04:00:00
Persistent=true
[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now cf-ip-update.timer
systemctl list-timers --all cf-ip-update.timer
echo "Done. Firewall unchanged."
