#!/bin/bash
# Checks networks, names, volumes, health checks and restarts.
# usage: e2e/networks.sh out/bloodman    (as root or as a user, with access to Docker Hub)
V=$(realpath "$1")
export BLOODMAN_DATA=${BLOODMAN_DATA:-$(mktemp -d /tmp/bloodman-networks.XXXX)}
pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  $3"; fi
}
# Waits up to ten seconds until a command prints something.
until_is() { for _ in $(seq 100); do [ "$(eval "$2" 2>/dev/null)" = "$1" ] && break; sleep 0.1; done; eval "$2"; }
status() { "$V" ps -a --json | python3 -I -c 'import json, sys; print(*[c["status"] + (":" + c["health"] if c.get("health") else "") for c in json.load(sys.stdin) if c["name"] == sys.argv[1]])' "$1"; }
ip_of() { "$V" inspect "$1" | sed -n 's/^  "ip": "\(.*\)".*/\1/p'; }
"$V" pull alpine >/dev/null 2>&1 || { echo "cannot pull alpine"; exit 1; }
serve='while true; do printf "HTTP/1.0 200 OK\r\n\r\nfrom $NAME" | nc -l -p 80; done'

"$V" network create front back >/dev/null
check "networks are listed" "back front" "$(echo $("$V" network ls -q))"
"$V" run -d --name api -e NAME=api --network name=back,alias=service alpine sh -c "$serve" >/dev/null
"$V" run -d --name web -e NAME=web --network front --network back alpine sh -c "$serve" >/dev/null
"$V" run -d --name plain -e NAME=plain alpine sh -c "$serve" >/dev/null
sleep 0.3
check "by name" "from api" "$("$V" exec web wget -T 3 -qO- http://api/)"
check "by another name" "from api" "$("$V" exec web wget -T 3 -qO- http://service/)"
check "one that came later" "from web" "$("$V" exec api wget -T 3 -qO- http://web/)"
check "in two networks" "eth0 eth1 lo" "$(echo $("$V" exec web ls /sys/class/net))"
"$V" run -d --name lone --network front alpine sleep 60 >/dev/null
check "a name from another network is not known" "1" "$("$V" exec lone wget -T 3 -qO- http://api/ >/dev/null 2>&1; echo $?)"
check "nor is its address reached" "closed closed closed" "$(for to in api plain; do "$V" exec lone nc -w 1 "$(ip_of $to)" 80 </dev/null >/dev/null 2>&1 && echo open || echo closed; done | tr '\n' ' ')$("$V" exec plain nc -w 1 "$(ip_of api)" 80 </dev/null >/dev/null 2>&1 && echo open || echo closed)"
check "the way out is open" "yes" "$("$V" exec lone ping -c 1 -W 2 "$(ip route get 1.1.1.1 | sed -n 's/.*src \([0-9.]*\).*/\1/p')" >/dev/null && echo yes)"
check "a network in use stays" 1 "$("$V" network rm front >/dev/null 2>&1; echo $?)"
"$V" rm -f api >/dev/null
check "a name that is gone" "1" "$("$V" exec web wget -T 3 -qO- http://api/ >/dev/null 2>&1; echo $?)"
"$V" run -d --name pub --network back -e NAME=pub -p 127.0.0.1:18092:80 alpine sh -c "$serve" >/dev/null; sleep 0.3
check "published port" "from pub" "$(curl -s --noproxy 127.0.0.1 -m 5 http://127.0.0.1:18092/)"
# BusyBox's nc would answer only the first who asks.
"$V" run -d --name post --network back -p 127.0.0.1:18093:53/udp -p 18094:53/udp -p 127.0.0.1:18093:80 perl:5-slim perl -MIO::Socket::INET -e '$s = IO::Socket::INET->new(Proto => "udp", LocalPort => 53) or die; while (1) { $s->send($t) if defined $s->recv($t, 70000) }' >/dev/null 2>&1; sleep 0.5
check "UDP: many askers at once, big datagrams, and answers from the address that was asked" "60 60 60 True" "$(python3 -I -c '
import os, socket, sys
def ask(to, size, n=60):
    all = [(socket.socket(socket.AF_INET, socket.SOCK_DGRAM), os.urandom(size)) for _ in range(n)]
    good = 0
    for s, text in all: s.settimeout(3); s.connect(to)
    for s, text in all: s.send(text)
    for s, text in all:
        try: good += s.recv(70000) == text
        except OSError: pass
    return good
print(ask(("127.0.0.1", 18093), 20), ask(("127.0.0.9", 18094), 30), sum(ask(("127.0.0.1", 18093), 1400, 1) for _ in range(60)), ask(("127.0.0.1", 18093), 60000, 1) == 1)')"
check "its port is shown" "127.0.0.1:18093:53/udp 18094:53/udp 127.0.0.1:18093:80" "$("$V" ps --json | python3 -I -c 'import json, sys; print(*[p for c in json.load(sys.stdin) if c["name"] == "post" for p in c["ports"]])')"
check "a UDP port is taken only once" "125 1" "$("$V" run --rm -p 127.0.0.1:18093:53/udp alpine true >/dev/null 2>"$BLOODMAN_DATA/said"; echo $?) $(grep -c 'UDP port 18093' "$BLOODMAN_DATA/said")"
# Someone in the first network asks with the address of a container in another one, which must not get the answer.
"$V" run -d --name ear --network front alpine sh -c 'timeout 4 nc -u -l -p 99; echo end' >/dev/null
"$V" run --rm --cap-add NET_ADMIN alpine sh -c "ip addr add $(ip_of ear)/32 dev eth0; echo fake | nc -u -w 2 -s $(ip_of ear) -p 99 10.213.0.1 18094" >/dev/null 2>&1
check "no answers into another network" "end" "$(until_is end '"$V" logs ear')"
check "relays that end are told of" "2" "$(pkill -9 -f "^bloodman datagrams $("$V" inspect post | sed -n 's/^  "id": "\(............\).*/\1/p')"; until_is 2 '"$V" logs post 2>&1 | grep -c "UDP ports is closed"')"
"$V" rm -f post ear >/dev/null
check "and is free again" 0 "$(ss -lun | grep -c ':1809[34] ')"
"$V" rm -f web plain lone pub >/dev/null; "$V" network rm front back >/dev/null
check "nothing left of networks" "0 0" "$(ls /sys/class/net | grep -c '^bloodman-') $(iptables-save 2>/dev/null | grep -c 'bloodman-')"

check "a new volume has the image's files" "$("$V" run --rm alpine ls /etc/apk | tr '\n' ' ')" "$("$V" run --rm -v seeded:/etc/apk alpine ls /etc/apk | tr '\n' ' ')"
check "and the owner" "1777 1777" "$("$V" run --rm alpine stat -c %a /tmp) $("$V" run --rm -v tmp:/tmp alpine stat -c %a /tmp)"
check "volumes are listed and removed" "seeded tmp seeded" "$(echo $("$V" volume ls -q) $("$V" volume rm seeded))"

long=$(printf 'n%.0s' $(seq 64)); "$V" run --rm -v "$long:/a" -v /b alpine true
check "only volumes without a name go with the container" "$long tmp" "$(echo $("$V" volume ls -q))"
"$V" run -d --rm --name loud --health-cmd 'head -c 9000000 /dev/zero | tr "\0" x' --health-interval 100ms alpine sleep 60 >/dev/null
check "what a check prints is cut" "running:healthy 4096" "$(until_is running:healthy 'status loud') $(stat -c %s "$BLOODMAN_DATA"/containers/*/health.out)"
"$V" stop -t 1 loud >/dev/null

"$V" run -d --name sick --health-cmd 'test -e /well' --health-interval 200ms --health-retries 2 alpine sleep 60 >/dev/null
check "starting, then unhealthy" "running:starting running:unhealthy" "$(status sick) $(until_is running:unhealthy 'status sick')"
"$V" exec sick touch /well
check "healthy" "running:healthy" "$(until_is running:healthy 'status sick')"
"$V" rm -f sick >/dev/null
"$V" run -d --name slow --health-cmd 'sleep 9' --health-interval 100ms --health-timeout 200ms --health-retries 1 alpine sleep 60 >/dev/null
check "a check that takes too long" "running:unhealthy" "$(until_is running:unhealthy 'status slow')"; "$V" rm -f slow >/dev/null

"$V" run -d --name again --restart on-failure:2 alpine sh -c 'echo run; exit 3' >/dev/null
check "starts again twice" "exited run run run" "$(until_is exited 'status again') $(echo $("$V" logs again))"; "$V" rm again >/dev/null
"$V" run -d --name keep --restart always alpine sh -c 'echo run; sleep 0.3' >/dev/null
check "starts again after a good end" "3" "$(until_is 3 '"$V" logs keep | head -3 | wc -l')"
check "stop ends it for good" "keep exited exited" "$("$V" stop -t 1 keep) $(status keep) $(sleep 1; status keep)"
"$V" start keep >/dev/null; "$V" rm -f keep >/dev/null
check "rm --force while it starts again and again" "" "$("$V" run -d --name loop --restart always alpine false >/dev/null; sleep 0.5; "$V" rm -f loop >/dev/null; sleep 0.5; status loop)"
"$V" run -d --name deaf --restart always alpine sleep 60 >/dev/null
check "kill ends it for good" "exited" "$("$V" kill deaf >/dev/null; until_is exited 'status deaf')"; "$V" rm deaf >/dev/null
check "nothing left" "0 0 0" "$(ls "$BLOODMAN_DATA/containers" | wc -l) $(grep -c "$BLOODMAN_DATA" /proc/mounts) $(ps -eo args | grep -c '[b]loodman keeper')"
echo; echo "$pass of $all passed"
[ "$pass" = "$all" ]
