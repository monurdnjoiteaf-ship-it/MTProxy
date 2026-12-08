#!/bin/bash
set -euo pipefail
[ "$(id -u)" = 0 ]
test -x /usr/local/bin/cf-ip-update.sh
command -v nft >/dev/null
cat > /usr/local/bin/cf-origin-apply <<'EOF'
#!/bin/bash
set -euo pipefail
t=$(mktemp)
trap 'rm -f "$t"' EXIT
python3 - > "$t" <<'PY'
import ipaddress
a={}
for v in (4,6):
 a[v]=[ipaddress.ip_network(x) for x in open(f'/root/cf-ipv{v}.txt').read().split()]
 if not a[v] or any(x.version!=v or not x.is_global or x.prefixlen==0 for x in a[v]): raise ValueError('Invalid list')
print('add table inet cf_origin_guard')
print('delete table inet cf_origin_guard')
print('table inet cf_origin_guard {')
for v,typ in [(4,'ipv4_addr'),(6,'ipv6_addr')]:
 print(f' set cf{v} {{ type {typ}; flags interval; auto-merge; elements = {{ '+', '.join(map(str,a[v]))+' } }')
print(' chain ingress { type filter hook input priority -5; policy accept;')
print(' iifname "lo" accept')
print(' ip saddr @cf4 accept')
print(' ip6 saddr @cf6 accept')
print(' tcp dport 443 counter drop')
print(' udp dport 443 counter drop')
print(' } }')
PY
nft -c -f "$t"
nft -f "$t"
EOF
chmod 755 /usr/local/bin/cf-origin-apply
cat > /etc/systemd/system/cf-origin-guard.service <<'EOF'
[Unit]
Description=Cloudflare HTTPS origin guard
After=nftables.service
Before=caddy.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/cf-origin-apply
ExecStop=-/usr/sbin/nft delete table inet cf_origin_guard
[Install]
WantedBy=multi-user.target
EOF
mkdir -p /etc/systemd/system/cf-ip-update.service.d
printf '[Service]\nExecStartPost=/usr/local/bin/cf-origin-apply\n' > /etc/systemd/system/cf-ip-update.service.d/origin.conf
systemctl daemon-reload
/usr/local/bin/cf-ip-update.sh
systemctl enable --now cf-origin-guard.service
nft list table inet cf_origin_guard
echo 'HTTPS guard enabled. HTTP and SSH unchanged.'
