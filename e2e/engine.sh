#!/bin/bash
# Runs containers with Bloodman's own engine and checks what they do.
# usage: e2e/engine.sh out/bloodman    (as root, or as a user with numbers in /etc/subuid; with access to Docker Hub)
V=$(realpath "$1")
export BLOODMAN_DATA=${BLOODMAN_DATA:-$(mktemp -d /tmp/bloodman-engine.XXXX)}
pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  $3"; fi
}
"$V" pull alpine 2>/dev/null >/dev/null || { echo "cannot pull alpine"; exit 1; }

check "output" "hello" "$("$V" run --rm alpine echo hello 2>&1)"
"$V" run --rm alpine sh -c 'echo out; echo err >&2; exit 7' >/tmp/o.$$ 2>/tmp/e.$$
check "exit code" 7 $?
check "both streams" "out err" "$(cat /tmp/o.$$) $(cat /tmp/e.$$)"; rm -f /tmp/o.$$ /tmp/e.$$
check "input" "typed" "$(echo typed | "$V" run --rm -i alpine cat)"
check "no input unless asked" "" "$(echo typed | "$V" run --rm alpine cat)"
check "missing program" 127 "$("$V" run --rm alpine nothere >/dev/null 2>&1; echo $?)"
check "environment and directory" "b /usr" "$("$V" run --rm -e A=b -w /usr alpine sh -c 'echo $A $PWD')"
check "user by name" "uid=65534(nobody) gid=65534(nobody) groups=65534(nobody)" "$("$V" run --rm -u nobody alpine id)"
check "no power for other users" "CapEff:	0000000000000000" "$("$V" run --rm -u nobody alpine grep CapEff /proc/self/status)"
check "its own processes only" 1 "$("$V" run --rm alpine sh -c 'echo $$')"
# A user gets limits only from cgroup v2 and a systemd of their own.
LIMITS=yes; [ "$(id -u)" = 0 ] || [ -e /sys/fs/cgroup/cgroup.controllers -a -e "/run/user/$(id -u)/bus" ] || LIMITS=
[ -n "$LIMITS" ] || check "a limit that has no effect is told" "--memory --cpus --pids-limit" "$(echo $("$V" run --rm --network none -m 64m --cpus 1 --pids-limit 50 alpine true 2>&1 | grep -o -- "--[a-z-]* has no effect" | cut -d" " -f1))"
[ -z "$LIMITS" ] || check "memory limit" 67108864 "$("$V" run --rm -m 64m alpine sh -c 'cat /sys/fs/cgroup/memory/memory.limit_in_bytes /sys/fs/cgroup/memory.max 2>/dev/null')"
check "read-only root" "Read-only file system" "$("$V" run --rm --read-only alpine touch /x 2>&1 | sed 's/.*: //')"
check "terminal" "/dev/pts/0" "$(script -qec "$V run --rm -it alpine tty" /dev/null </dev/null | tr -d '\r')"

mkdir -p "$BLOODMAN_DATA/share"; echo shared >"$BLOODMAN_DATA/share/f"
check "volume" "shared" "$("$V" run --rm -v "$BLOODMAN_DATA/share:/s" alpine cat /s/f)"
check "read-only volume" "Read-only file system" "$("$V" run --rm -v "$BLOODMAN_DATA/share:/s:ro" alpine touch /s/g 2>&1 | sed 's/.*: //')"
check "named volume keeps files" "kept" "$("$V" run --rm -v box:/b alpine sh -c 'echo kept >/b/f'; "$V" run --rm -v box:/b alpine cat /b/f)"
check "changes stay in the container" "" "$("$V" run --rm alpine touch /new; "$V" run --rm alpine ls /new 2>/dev/null)"

check "volume from this directory" "shared" "$(cd "$BLOODMAN_DATA/share"; "$V" run --rm -v ./:/s alpine cat /s/f)"
check "first process" "init sh" "$("$V" run --rm --init alpine sh -c 'cat /proc/1/comm; cat /proc/$$/comm; true' | tr '\n' ' ' | sed 's/ $//')"
check "first process gives the exit code" "5 127" "$("$V" run --rm --init alpine sh -c 'exit 5'; echo -n "$? "; "$V" run --rm --init alpine nothere 2>/dev/null; echo $?)"
"$V" run -d --name sig --init alpine sh -c 'trap "exit 9" TERM; while true; do sleep 0.1; done' >/dev/null; sleep 0.5; "$V" stop -t 5 sig >/dev/null
check "first process passes on signals" 'exited (9)' "$("$V" ps -a | grep -o 'exited (9)')"; "$V" rm sig >/dev/null
"$V" run --name bad alpine nothere 2>/dev/null
check "a container that did not start has ended" 'exited (127)' "$("$V" ps -a | grep -o 'exited (127)')"; "$V" rm bad >/dev/null

# The kernel refuses to follow ".." while something is renamed anywhere, and asks to be asked again.
mkdir "$BLOODMAN_DATA/busy"; python3 -I -c '
import os, sys
os.chdir(sys.argv[1]); os.mkdir("a"); parent = os.getppid()
while os.getppid() == parent: os.rename("a", "b"); os.rename("b", "a")' "$BLOODMAN_DATA/busy" & BUSY=$!; sleep 0.3
check "starts while files are renamed" "20" "$(for _ in $(seq 20); do "$V" run --rm --network none -v "$BLOODMAN_DATA/busy:/var/run/a/b" alpine echo ok 2>&1; done | grep -c '^ok')"
mkdir "$BLOODMAN_DATA/linked"; printf 'FROM alpine\nRUN mkdir /users && mv /etc/passwd /etc/group /users && ln -s ../users/passwd ../users/group /etc\nUSER guest\n' >"$BLOODMAN_DATA/linked/Dockerfile"
"$V" build -q -t linked "$BLOODMAN_DATA/linked" >/dev/null 2>&1
check "and with the groups of the image" "20" "$(for _ in $(seq 20); do "$V" run --rm --network none --user 405 linked id -g 2>&1; done | grep -c '^100$')"
kill $BUSY; wait $BUSY 2>/dev/null

"$V" run -d --name web -p 127.0.0.1:18080:80 alpine sh -c 'echo started; while true; do printf "HTTP/1.0 200 OK\r\n\r\nweb works" | nc -l -p 80; done' >/dev/null
sleep 0.5
check "published port" "web works" "$(curl -s --noproxy 127.0.0.1 -m 5 http://127.0.0.1:18080/)"
ip=$("$V" inspect web | sed -n 's/.*"ip": "\(.*\)".*/\1/p')
check "from another container" "web works" "$("$V" run --rm alpine sh -c "wget -qO- http://$ip/")"
check "no network" "1" "$("$V" run --rm --network none alpine sh -c 'ls /sys/class/net | wc -l')"
check "ps" "web running" "$("$V" ps | awk 'NR == 2 { for (i = 1; i <= NF; i++) if ($i == "running") print $NF, $i }')"
check "logs" "started" "$("$V" logs web | head -1)"
check "exec passes a variable by name" "here" "$(Y=here "$V" exec -e Y web sh -c 'echo $Y')"
check "exec" "x root" "$("$V" exec -e X=x web sh -c 'echo $X $(whoami)')"
check "exec exit code" 5 "$("$V" exec web sh -c 'exit 5'; echo $?)"
check "exec input" "typed" "$(echo typed | "$V" exec -i web cat)"
check "same name twice" 125 "$("$V" run --name web alpine true >/dev/null 2>&1; echo $?)"
check "rm needs force" 1 "$("$V" rm web >/dev/null 2>&1; echo $?)"
"$V" run -d --name echo -p 127.0.0.1:18777:80 alpine nc -lk -p 80 -e cat >/dev/null; sleep 0.3
check "a port carries all bytes both ways, and the end" "same same" "$(python3 -I -c '
import hashlib, os, socket, threading
data = os.urandom(1 << 20) * 16
def one(slow):
    s = socket.create_connection(("127.0.0.1", 18777), 20); got = hashlib.sha256()
    t = threading.Thread(target=lambda: (s.sendall(data), s.shutdown(1))); t.start()
    while b := s.recv(1 << 16): got.update(b)
    t.join(); return "same" if got.digest() == hashlib.sha256(data).digest() else "different"
print(one(0), one(0))')"
# Two processes serve all connections of a container, so none of them may be able to end or read the others.
carriers() { pgrep -f "^bloodman connections $("$V" inspect echo | sed -n 's/.*"id": "\(.\{12\}\).*/\1/p' | head -1)"; }
were=$(echo $(carriers))
check "who hangs up does not disturb others, and nobody gets their bytes" "100 right" "$(python3 -I -c '
import os, socket, struct, threading, time
right = []
def start():  # one after the other, because nc lets only a few wait, and Linux forgets the rest
    s = socket.create_connection(("127.0.0.1", 18777), 20); s.sendall(b"x"); s.recv(1); return s
def one(i, s):
    if i % 2:  # sends without ever reading, and then breaks the connection
        s.setblocking(False); end = time.time() + 1
        while time.time() < end:
            try: s.send(b"x" * 65536)
            except BlockingIOError: time.sleep(0.01)
        s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0)); s.close(); return
    for _ in range(20):
        part = os.urandom(5000); s.sendall(part); got = b""
        while len(got) < 5000 and (b := s.recv(5000 - len(got))): got += b
        if got != part: return
        time.sleep(0.1)
    right.append(i)
all = [threading.Thread(target=one, args=(i, start())) for i in range(200)]
for t in all: t.start()
for t in all: t.join()
print(len(right), "right")')"
check "and the same two processes still serve" "$were 2" "$(echo $(carriers)) $(carriers | wc -l)"
check "which have no rights" "0000000000000000 1 0000000000000000 1" "$(echo $(for p in $(carriers); do awk '/^CapPrm|^NoNewPrivs/ { print $2 }' "/proc/$p/status"; done))"
# As root outside, which a user can't end.
[ "$(id -u)" = 0 ] && { kill -9 $(carriers); sleep 1
check "others follow when they end" "2 back" "$(carriers | wc -l) $(python3 -I -c '
import socket
s = socket.create_connection(("127.0.0.1", 18777), 5); s.settimeout(5); s.sendall(b"back"); print(s.recv(4).decode())')"; }
"$V" rm -f echo >/dev/null
check "the port is free again" 0 "$(ss -ltn | grep -c 127.0.0.1:18777)"
check "nobody else may enter the data" 700 "$(stat -c %a "$BLOODMAN_DATA")"
if [ "$(id -u)" = 0 ]; then
python3 -I -c "import socket,time; s=socket.create_server(('', 18778)); time.sleep(20)" & HERE=$!; sleep 0.5
ip netns add bmnear; ip link add bmnear0 type veth peer name eth0 netns bmnear; ip addr add 10.214.77.1/24 dev bmnear0; ip link set bmnear0 up
ip -n bmnear addr add 10.214.77.2/24 dev eth0; ip -n bmnear link set eth0 up; ip -n bmnear route add default via 10.214.77.1
check "a neighbour reaches the machine, but no port that is not published" "open closed" "$(ip netns exec bmnear timeout 2 bash -c "echo >/dev/tcp/10.214.77.1/18778" 2>/dev/null && echo open || echo closed) $(ip netns exec bmnear timeout 2 bash -c "echo >/dev/tcp/$ip/80" 2>/dev/null && echo open || echo closed)"
ip link del bmnear0; ip netns del bmnear; kill $HERE
else
  check "a user's network holds no ports of the machine" closed "$("$V" run --rm alpine sh -c 'nc -w 1 10.213.0.1 18080 </dev/null >/dev/null 2>&1 && echo open || echo closed')"
  check "root in a container is the user outside" "$(id -u)" "$("$V" run --rm -v "$BLOODMAN_DATA/share:/s" alpine touch /s/mine; stat -c %u "$BLOODMAN_DATA/share/mine")"
  check "another user in it is nobody the machine knows" "$(($(sed -n "s/^$(id -un):\([0-9]*\):.*/\1/p" /etc/subuid) + 999))" "$("$V" run -d --name other -u 1000 alpine sleep 20 >/dev/null; ps -o uid= -p "$("$V" top other | awk 'NR == 2 { print $1 }')" | tr -d ' '; "$V" rm -f other >/dev/null)"
fi
"$V" run -d --name quiet -e TOKEN=hush-hush alpine sleep 60 >/dev/null; "$V" exec -e TOKEN=hush-hush quiet sh -c 'sleep 2; echo $TOKEN' >"$BLOODMAN_DATA/told" & sleep 1
check "secrets do not show in the list of processes" 0 "$(ps -eo args | grep -v "sh -c" | grep -c 'TOKEN=hush-hus[h]')"; wait $!
check "but arrive" "hush-hush hush-hush" "$(cat "$BLOODMAN_DATA/told") $("$V" exec quiet sh -c 'echo $TOKEN')"; "$V" rm -f quiet >/dev/null
check "exec leaves the person's terminal alone" "$(id -u)" "$(script -qec "$V exec -u 1234 web true; stat -c %u \$(tty)" /dev/null </dev/null | tr -d '\r' | tail -1)"
check "a name is free again after rm and --rm" "one two" "$(echo $("$V" run --name again --network none alpine echo one; "$V" rm again >/dev/null; "$V" run --rm --name again --network none alpine echo two; "$V" run --rm --name again --network none alpine true))"
mv "$BLOODMAN_DATA/names" "$BLOODMAN_DATA/../names-gone-$$" 2>/dev/null
check "a name from before names were kept" "125 kept" "$("$V" run --name web --network none alpine true >/dev/null 2>&1; echo $?) $("$V" exec web echo kept)"; rm -rf "$BLOODMAN_DATA/../names-gone-$$"
whole=$(cd "$BLOODMAN_DATA/containers"; grep -lE '"name": ?"web"' */container.json | cut -d/ -f1)
like=$("$V" run -d --name "$whole" --network none alpine sleep 60)
check "a whole ID comes before a name like it" "64 ${whole:0:12}" "${#whole} $("$V" exec "$whole" hostname)"; "$V" rm -f "$like" >/dev/null
"$V" exec web touch /mark
check "stop" "web" "$("$V" stop -t 1 web)"
check "status after stop" "exited (137)" "$("$V" ps -a | grep -o 'exited ([0-9?]*)')"
"$V" start web >/dev/null
check "start keeps files" "/mark" "$("$V" exec web ls /mark)"
check "rm --force" "web" "$("$V" rm -f web)"

for i in 1 2 3 4 5 6; do "$V" run --rm alpine echo "$i" & done >"$BLOODMAN_DATA/many"; wait
check "six at once" "1 2 3 4 5 6" "$(sort "$BLOODMAN_DATA/many" | tr '\n' ' ' | sed 's/ $//')"
check "nothing left" "0 0 0" "$(ls "$BLOODMAN_DATA/containers" | wc -l) $(grep -c "$BLOODMAN_DATA" /proc/mounts) $(ls /sys/class/net | grep -cE '^bm[0-9a-f]{10}$')"
echo; echo "$pass of $all passed"
[ "$pass" = "$all" ]
