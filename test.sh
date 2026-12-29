#!/usr/bin/env bash
# Runs as root on a throwaway VM. See README.md.
set -uo pipefail
cd "$(dirname "$0")"
mkdir -p out && chmod 777 out
R=out/results.md
CF="173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22 141.101.64.0/18 108.162.192.0/18 190.93.240.0/20 188.114.96.0/20 197.234.240.0/22 198.41.128.0/17 162.158.0.0/15 104.16.0.0/13 104.24.0.0/14 172.64.0.0/13 131.0.72.0/22 2400:cb00::/32 2606:4700::/32 2803:f800::/32 2405:b500::/32 2405:8100::/32 2a06:98c0::/29 2c0f:f248::/32"
PRIVATE="10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 ::/0"
PAGE="page only for the home network"

echo "| step | check | result |" > "$R"; echo "| --- | --- | --- |" >> "$R"
note() { echo "| $1 | $2 | $3 |" | tee -a "$R"; }

# --- cloudflared from the official repository
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg -o /usr/share/keyrings/cloudflare-main.gpg
echo 'deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main' > /etc/apt/sources.list.d/cloudflared.list
apt-get update -qq && apt-get install -y -qq cloudflared > /dev/null
{ cloudflared --version; systemctl --version | head -1; ssh -V 2>&1; uname -srm; grep PRETTY /etc/os-release; } > out/env.txt

# --- another device at home
ip netns add device
ip link add home0 type veth peer name eth0 netns device
ip addr add 192.168.50.1/24 dev home0 && ip link set home0 up
ip -n device addr add 192.168.50.2/24 dev eth0 && ip -n device link set eth0 up && ip -n device link set lo up
# at home, devices also get IPv6 addresses of the same kind as the internet (documentation range here)
sysctl -qw net.ipv6.conf.home0.disable_ipv6=0
ip -6 addr add 2001:db8:50::1/64 dev home0 nodad
ip -n device -6 addr add 2001:db8:50::2/64 dev eth0 nodad
mkdir -p /srv/device && echo "$PAGE" > /srv/device/index.html
ip netns exec device python3 -m http.server 80 --bind :: --directory /srv/device > /dev/null 2>&1 &

# --- users and keys, made here and gone with the VM
for u in worker owner; do
  useradd -m -s /bin/bash $u
  ssh-keygen -q -t ed25519 -N '' -f /root/$u-key
  install -d -m 700 -o $u -g $u /home/$u/.ssh
  install -m 600 -o $u -g $u /root/$u-key.pub /home/$u/.ssh/authorized_keys
done
W=$(id -u worker)
base='PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\n'
printf "${base}AllowUsers worker owner\n" > /etc/ssh/sshd_config.d/00-test.conf
systemctl restart ssh; sleep 1

unit() { # name target extra
  cat > /run/systemd/system/$1.service <<U
[Service]
ExecStart=/usr/bin/cloudflared --no-autoupdate tunnel --url $2
Environment=HOME=/tmp
DynamicUser=yes
CapabilityBoundingSet=
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateDevices=yes
Restart=on-failure
RestartSec=5
$3
U
}
address() { # wait for the unit's public name
  local inv log h
  for _ in $(seq 30); do
    inv=$(systemctl show -p InvocationID --value "$1")
    log=$(journalctl _SYSTEMD_INVOCATION_ID="$inv" --no-pager)
    h=$(grep -oE '[a-z0-9-]+\.trycloudflare\.com' <<< "$log" | grep -v '^api\.' | tail -1)
    if [ -n "$h" ] && grep -q 'Registered tunnel connection' <<< "$log"; then echo "$h"; return; fi
    sleep 1
  done
}
login() { # user host [proxy]
  local o=(-i /root/$1-key -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=25 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
  if [ "$2" = tunnel ]; then
    for _ in 1 2 3 4 5; do
      got=$(ssh "${o[@]}" -o ProxyCommand="cloudflared access ssh --hostname $SSHHOST" $1@$SSHHOST "${3:-whoami}" 2>&1 | tail -1); case "$got" in *"bad handshake"*) sleep 3 ;; *) break ;; esac
    done
  else
    got=$(ip netns exec device ssh "${o[@]}" $1@192.168.50.1 "${3:-whoami}" 2>&1 | tail -1)
  fi
  echo "$got"
}
ready() { # A new name can take minutes to appear. Ask the zone's own servers, which never cache a miss, then fix it in /etc/hosts.
  local a t=$SECONDS
  while [ $((SECONDS - t)) -lt 420 ]; do
    a=$(dig +short +time=2 +tries=1 @"$NS" "$1" A | grep -E '^[0-9.]+$' | head -1)
    [ -n "$a" ] && { echo "$a $1" >> /etc/hosts; echo "name ready after $((SECONDS - t)) s"; return; }
    sleep 3
  done
  echo "a tunnel name never appeared; this run cannot be used" >&2; exit 1
}
page() { # open the tunnel's address from the internet side; 530 means Cloudflare does not know the new name yet
  local code
  for _ in $(seq 8); do
    rm -f out/body.txt; touch out/body.txt
    code=$(curl -s -m 12 -o out/body.txt -w '%{http_code}' "https://$1/")
    [ "$code" = 530 ] || break; sleep 2
  done
  echo "$code, seen: $(grep -c "$PAGE" out/body.txt)"
}
dig -v > /dev/null 2>&1 || apt-get install -y -qq dnsutils > /dev/null
NS=$(dig +short NS trycloudflare.com | head -1)

limit="IPAddressDeny=any
IPAddressAllow=localhost
IPAddressAllow=$CF"
probe='{ curl -s -m 5 http://192.168.50.2/ || echo refused; }'
probe6='curl -s -m 5 "http://[2001:db8:50::2]/" || echo refused'
net='curl -s -m 15 -o /dev/null -w %{http_code} https://example.com/'

# all four tunnels start now, so that their names are ready before anything is measured
for state in before after; do
  [ $state = after ] && x="$limit" || x=""
  unit tun-ssh-$state ssh://localhost:22 "$x"; unit tun-dev-$state http://192.168.50.2:80 "$x"
done
systemctl daemon-reload; systemctl start tun-{ssh,dev}-{before,after}
declare -A NAME
for t in tun-{ssh,dev}-{before,after}; do NAME[$t]=$(address $t); [ -n "${NAME[$t]}" ] || { echo "$t did not start" >&2; exit 1; }; done
for t in "${!NAME[@]}"; do ready "${NAME[$t]}"; done

for state in before after; do
  if [ $state = after ]; then
    printf "${base}AllowUsers owner@192.168.50.* worker\n" > /etc/ssh/sshd_config.d/00-test.conf
    mkdir -p /etc/systemd/system/user-$W.slice.d
    printf '[Slice]\nIPAddressDeny=%s\nIPAddressAllow=localhost\n' "$PRIVATE" > /etc/systemd/system/user-$W.slice.d/50-no-lan.conf
    systemctl daemon-reload; systemctl restart ssh; loginctl terminate-user worker 2> /dev/null; sleep 2
  fi
  SSHHOST=${NAME[tun-ssh-$state]}; DEVHOST=${NAME[tun-dev-$state]}
  note $state "worker, SSH through the tunnel" "$(login worker tunnel)"
  note $state "C. owner, SSH through the tunnel" "$(login owner tunnel)"
  note $state "worker, SSH from the home network" "$(login worker lan)"
  note $state "owner, SSH from the home network" "$(login owner lan)"
  note $state "worker, HTTPS to the internet" "$(login worker tunnel "$net")"
  note $state "B. worker opens the other device" "$(login worker tunnel "$probe")"
  note $state "B. same, over IPv6" "$(login worker tunnel "$probe6")"
  # a job left running after the connection closes
  login worker tunnel "nohup setsid sh -c 'sleep 3; $probe > /tmp/later-$state 2>&1' > /dev/null 2>&1 & echo started" > /dev/null
  sleep 9; note $state "B. same, from a job left behind after logout" "$(tail -1 /tmp/later-$state)"
  note $state "A. tunnel pointed at the other device: HTTP status, page seen (1) or not (0)" "$(page "$DEVHOST")"
  journalctl -u tun-dev-$state -u tun-ssh-$state --no-pager | grep -E 'ERR|WRN' | sed -E 's/^.*cloudflared\[[0-9]+\]: //' | tail -8 > out/tunnel-errors-$state.txt
done
rm -f out/body.txt
cat out/env.txt
