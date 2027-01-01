#!/bin/bash
# Runs the real Docker with Bloodman in the place of runc and compares what both answer.
# usage: e2e/docker.sh path/to/bloodman   (as root, with Docker's own programs installed)
# Nothing in here may harm the machine when Bloodman fails to confine a container: protections are
# looked at, not attacked.
set -u
BOX=$(mktemp -d /tmp/bloodman-docker.XXXX); BAD=0; RAN=0
# By this name the program takes the command line of runc.
BIN=$BOX/bloodman-runc; ln -s "$(realpath "$1")" "$BIN"
mkdir "$BOX/vol"
dockerd --data-root "$BOX/data" --exec-root "$BOX/exec" -H "unix://$BOX/s" -p "$BOX/pid" --bip 172.31.77.1/24 \
  --add-runtime "bloodman=$BIN" >"$BOX/log" 2>&1 &
DAEMON=$!
trap 'kill $DAEMON; wait $DAEMON 2>/dev/null; echo "daemon data is in $BOX"' EXIT
d() { docker -H "unix://$BOX/s" "$@"; }
for _ in $(seq 100); do d info >/dev/null 2>&1 && break; sleep 0.2; done
d pull -q alpine >/dev/null || { echo "cannot pull alpine"; exit 2; }

# same NAME ARGS...: `docker run ARGS` must print the same and exit the same with both runtimes.
same() {
  local name=$1; shift; RAN=$((RAN+1))
  local a b ra rb
  (timeout 30 docker -H "unix://$BOX/s" run --rm --runtime runc "$@" >"$BOX/a" 2>"$BOX/ae" < <(echo typed); echo $? >"$BOX/ar") &
  timeout 30 docker -H "unix://$BOX/s" run --rm --runtime bloodman "$@" >"$BOX/b" 2>"$BOX/be" < <(echo typed); rb=$?
  wait $!; ra=$(cat "$BOX/ar")
  # runc's own words around a reason are not compared.
  a=$(cat "$BOX/a"; sed 's/runc create failed: .*container init: //' "$BOX/ae"); b=$(cat "$BOX/b" "$BOX/be")
  if [ "$a" = "$b" ] && [ $ra = $rb ]; then echo "ok    $name"; else
    BAD=$((BAD+1)); echo "FAIL  $name"; echo "  runc   ($ra): ${a:0:900}"; echo "  bloodman ($rb): ${b:0:900}"; fi
}
# The same, for what ends one way or another by chance, with runc too: up to eight tries to be alike.
eventually() { local i bad=$BAD ran=$RAN; for i in 1 2 3 4 5 6 7 8; do BAD=$bad; RAN=$ran; same "$@" >"$BOX/said"; [ $BAD = $bad ] && break; done; cat "$BOX/said"; }
# check NAME COMMAND...: the command must succeed.
check() { local name=$1; shift; RAN=$((RAN+1)); if "$@" >"$BOX/out" 2>&1; then echo "ok    $name"; else BAD=$((BAD+1)); echo "FAIL  $name"; head -c 900 "$BOX/out"; fi; }

same "output and exit code" alpine sh -c 'echo out; echo err >&2; exit 7'
same "user, groups, home" -u 1000:1000 --group-add 7 alpine sh -c 'id; echo $HOME; umask'
same "capabilities" alpine grep -E 'Cap|NoNew|Seccomp:' /proc/self/status
same "capabilities of a plain user" -u 12 alpine grep -E 'Cap|NoNew|Seccomp:' /proc/self/status
same "all capabilities dropped" --cap-drop ALL --cap-add NET_ADMIN alpine grep Cap /proc/self/status
same "no new privileges" --security-opt no-new-privileges alpine grep -E 'NoNew|Seccomp:' /proc/self/status
same "devices" alpine sh -c 'ls -l /dev | awk "{print \$1,\$3,\$4,\$5,\$6,\$NF}" | grep -v -e total -e pts -e shm -e mqueue'
same "mounts" alpine sh -c 'awk "{print \$2,\$3,\$4}" /proc/mounts | grep -v -e "^/ " -e lowerdir -e "^/sys/fs/cgroup tmpfs" -e " tmpfs ro," | sort'
same "hidden files" alpine sh -c 'wc -c < /proc/kcore; ls /proc/acpi /sys/firmware; grep -E " /proc/(sys|sysrq-trigger|irq|bus|fs) " /proc/mounts'
same "seccomp refuses" alpine sh -c 'unshare -U true; unshare -m true; mount -t tmpfs x /mnt; echo $?'
same "read-only root" --read-only --tmpfs /t alpine sh -c 'touch /x; touch /t/x && echo ok'
same "volumes" -v "$BOX/vol:/r:ro" -v "$BOX/vol:/b" alpine sh -c 'echo hi > /b/f; cat /r/f; touch /r/x'
same "limits" -m 64m --cpus 0.5 --pids-limit 50 --ulimit nofile=100:200 alpine sh -c 'ulimit -n; ulimit -Hn; cat /sys/fs/cgroup/memory*/memory.limit_in_bytes /sys/fs/cgroup/memory.max /sys/fs/cgroup/pids*/pids.max /sys/fs/cgroup/pids.max 2>/dev/null'
# On GitHub's machines, 1 of 10 such containers ended with 137 as a whole, with runc as with Bloodman, and the others lost only tail.
eventually "out of memory" -m 16m alpine sh -c '(head -c 64m /dev/zero | tail | wc -c) 2>/dev/null; echo done'
same "device rules" alpine sh -c 'mknod /tmp/n c 1 3 && echo x > /tmp/n && echo fine; mknod /tmp/t c 10 200 && head -c 0 /tmp/t; echo $?'
same "host namespaces" --net host --ipc host alpine readlink /proc/self/ns/net /proc/self/ns/ipc
same "network" alpine sh -c 'ip -4 addr show eth0 | grep -c inet; hostname -i | cut -d. -f1-3'
same "sysctl" --sysctl net.core.somaxconn=77 alpine cat /proc/sys/net/core/somaxconn
same "loopback" --network none alpine sh -c 'ping -c1 -W1 127.0.0.1 | grep received'
same "hostname" -h boat alpine hostname
same "missing program" alpine nosuch
same "not executable" alpine /etc/passwd
same "missing directory is made" -w /a/b alpine pwd
same "terminal" -t alpine sh -c 'tty; test -t 0 && stty size; ls -l /dev/console | cut -c1-10'
same "input" -i alpine cat
same "init" --init alpine ps -o comm
same "signal exit" alpine sh -c 'kill -9 $$'

d run -d --name box --runtime bloodman -m 64m alpine sleep 300 >/dev/null
check "exec" d exec box true
check "exec gives its exit code" sh -c "docker -H unix://$BOX/s exec box sh -c 'exit 9'; test \$? = 9"
check "exec as a user" sh -c "docker -H unix://$BOX/s exec -u 5:6 -w /tmp -e A=b box sh -c 'id -u; id -g; pwd; echo \$A' | tr '\n' ' ' | grep -x '5 6 /tmp b '"
check "exec is confined" sh -c "docker -H unix://$BOX/s exec box grep -E 'CapEff|Seccomp:' /proc/self/status | tr -d '[:space:]' | grep -x CapEff:00000000a80425fbSeccomp:2"
check "exec of nothing" sh -c "docker -H unix://$BOX/s exec box nosuch; test \$? = 127"
check "exec with a terminal" sh -c "docker -H unix://$BOX/s exec -t box tty | grep /dev/pts"
check "top" sh -c "docker -H unix://$BOX/s top box | grep 'sleep 300'"
check "pause" d pause box
check "paused is seen" sh -c "docker -H unix://$BOX/s ps | grep Paused"
check "unpause" d unpause box
check "update" d update -m 32m --memory-swap 32m box
check "stats" sh -c "docker -H unix://$BOX/s stats --no-stream box | grep 32MiB"
check "restart" d restart -t 0 box
check "exec after restart" d exec box true
check "eight at once" sh -c "for i in 1 2 3 4 5 6 7 8; do docker -H unix://$BOX/s run --rm --runtime bloodman alpine true & done; wait"
check "stop" d stop -t 1 box
check "remove" d rm box
check "nothing is left over" sh -c "! ls $BOX/exec/runtime-runc/moby/* 2>/dev/null"
echo; echo "$((RAN-BAD)) of $RAN passed"; [ $BAD = 0 ]
