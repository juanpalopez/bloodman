#!/bin/bash
# Runs the same containers under Podman with runc and with Bloodman, and compares what both answer.
# usage: e2e/podman.sh path/to/bloodman   (as root, with podman and runc installed)
# DRIVER=systemd lets systemd make the cgroups, and OTHER=crun compares with crun.
set -u; DRIVER=${DRIVER:-cgroupfs}; OTHER=${OTHER:-runc}
BOX=$(mktemp -d /tmp/bloodman-podman.XXXX); BAD=0; RAN=0
BIN=$BOX/bloodman-runc; ln -s "$(realpath "$1")" "$BIN"; mkdir "$BOX/vol"
A=docker.io/library/alpine
p() { podman --root "$BOX/root" --runroot "$BOX/run" --cgroup-manager "$DRIVER" "$@"; }
# Podman's helper leaves a file where it starts when a container runs out of memory.
cd "$BOX"
trap 'cd /; p rm -af -t 0 >/dev/null 2>&1; p system reset -f >/dev/null 2>&1; rm -rf "$BOX"' EXIT
p pull -q $A >/dev/null || { echo "cannot pull alpine"; exit 2; }
same() {
  local name=$1; shift; RAN=$((RAN+1)); local a b ra rb
  (echo typed | timeout 40 podman --root "$BOX/root" --runroot "$BOX/run" --cgroup-manager "$DRIVER" --runtime "$OTHER" run --rm "$@" >"$BOX/a" 2>"$BOX/ae"; echo $? >"$BOX/ar") &
  echo typed | timeout 40 podman --root "$BOX/root" --runroot "$BOX/run" --cgroup-manager "$DRIVER" --runtime "$BIN" run --rm "$@" >"$BOX/b" 2>"$BOX/be"; rb=$?
  wait $!; ra=$(cat "$BOX/ar")
  a=$(cat "$BOX/a"; tail -c 900 "$BOX/ae"); b=$(cat "$BOX/b"; tail -c 900 "$BOX/be")
  # The words of a failed start name the runtime, so there only the exit code is compared.
  [ $ra -ge 125 ] && [ $ra -le 127 ] && a=$(cat "$BOX/a") && b=$(cat "$BOX/b")
  if [ "$a" = "$b" ] && [ $ra = $rb ]; then echo "ok    $name"; else
    BAD=$((BAD+1)); echo "FAIL  $name"; echo "  runc     ($ra): ${a:0:900}"; echo "  bloodman ($rb): ${b:0:900}"; cat "$BOX/be" | head -c 400; fi
}
# The same, for what ends one way or another by chance, with runc too: up to eight tries to be alike.
eventually() { local i bad=$BAD ran=$RAN; for i in 1 2 3 4 5 6 7 8; do BAD=$bad; RAN=$ran; same "$@" >"$BOX/said"; [ $BAD = $bad ] && break; done; cat "$BOX/said"; }
check() { local name=$1; shift; RAN=$((RAN+1)); if "$@" >"$BOX/out" 2>&1; then echo "ok    $name"; else BAD=$((BAD+1)); echo "FAIL  $name"; head -c 900 "$BOX/out"; fi; }
q() { p --runtime "$BIN" "$@"; }
is() { [ "$("${@:2}" 2>&1 | tr -d '\r' | tr '\n' ' ')" = "$1 " ]; }
exits() { "${@:2}"; [ $? = "$1" ]; }

same "output and exit code" $A sh -c 'echo out; echo err >&2; exit 7'
same "user and groups" -u 1000:1000 --group-add 7 $A sh -c 'id; umask'
same "capabilities" $A grep -E 'Cap|NoNew|Seccomp:' /proc/self/status
same "capabilities of a plain user" -u 12 $A grep -E 'Cap|NoNew|Seccomp:' /proc/self/status
same "no new privileges" --security-opt no-new-privileges $A grep -E 'NoNew|Seccomp:' /proc/self/status
same "privileged" --privileged $A grep -E 'CapEff|Seccomp:' /proc/self/status
same "devices" $A sh -c 'ls -l /dev | awk "{print \$1,\$3,\$4,\$5,\$6,\$NF}" | grep -v -e total -e pts -e shm -e mqueue'
# crun hides files behind the machine's /dev/null, and runc and Bloodman behind one of their own.
same "mounts" $A sh -c 'awk "{print \$2,\$3}" /proc/mounts | grep -v -e "^/ " | sed "s/ devtmpfs/ tmpfs/" | sort'
same "hidden files" $A sh -c 'wc -c < /proc/kcore; ls /proc/acpi /sys/firmware; grep -cE " /proc/(sys|sysrq-trigger|irq|bus|fs) " /proc/mounts'
same "seccomp refuses" $A sh -c 'unshare -m true; mount -t tmpfs x /mnt; echo $?'
same "read-only root" --read-only --read-only-tmpfs=false --tmpfs /t $A sh -c 'touch /x; touch /t/x && echo ok'
same "volumes" -v "$BOX/vol:/r:ro" -v "$BOX/vol:/b" $A sh -c 'echo hi > /b/f; cat /r/f; touch /r/x'
same "limits" -m 64m --cpus 0.5 --pids-limit 50 --ulimit nofile=100:200 $A sh -c 'ulimit -n; ulimit -Hn; cat /sys/fs/cgroup/memory*/memory.limit_in_bytes /sys/fs/cgroup/memory.max /sys/fs/cgroup/pids*/pids.max /sys/fs/cgroup/pids.max 2>/dev/null'
# On GitHub's machines, 1 of 10 such containers ended with 137 as a whole, with runc as with Bloodman, and the others lost only tail.
eventually "out of memory" -m 16m $A sh -c '(head -c 64m /dev/zero | tail | wc -c) 2>/dev/null; echo done'
same "network" $A sh -c 'ip -4 addr show eth0 | grep -c inet'
same "host network" --net host $A readlink /proc/self/ns/net
same "no network" --network none $A sh -c 'ping -c1 -W1 127.0.0.1 | grep received'
same "sysctl" --sysctl net.core.somaxconn=77 $A cat /proc/sys/net/core/somaxconn
same "hostname" -h boat $A hostname
same "missing program" $A nosuch
same "not executable" $A /etc/passwd
same "terminal" -t $A sh -c 'tty; test -t 0 && echo yes'
same "input" -i $A cat
same "signal exit" $A sh -c 'kill -9 $$'
same "user namespace" --uidmap 0:100000:5000 --gidmap 0:100000:5000 $A sh -c 'id -u; cat /proc/self/uid_map; touch /f; stat -c %u /f /proc/1'

check "start detached" q run -d --name box -m 64m $A sleep 300
check "exec" is "5 6 /tmp b" q exec -u 5:6 -w /tmp -e A=b box sh -c 'id -u; id -g; pwd; echo $A'
check "exec gives its exit code" exits 9 q exec box sh -c 'exit 9'
check "exec of nothing" exits 127 q exec box nosuch
check "exec with a terminal" sh -c "podman --root $BOX/root --runroot $BOX/run --runtime $BIN exec -t box tty | grep /dev/pts"
check "pause" q pause box
check "paused is seen" is paused q inspect -f '{{.State.Status}}' box
check "unpause" q unpause box
check "update" q update -m 32m box
check "update took hold" is 33554432 q exec box sh -c 'cat /sys/fs/cgroup/memory/memory.limit_in_bytes 2>/dev/null || cat /sys/fs/cgroup/memory.max'
check "stats" q stats --no-stream box
check "top" sh -c "podman --root $BOX/root --runroot $BOX/run --runtime $BIN top box args | grep 'sleep 300'"
check "restart" q restart -t 0 box
check "stop" q stop -t 1 box
check "remove" q rm box
check "pod of two that share a network" sh -c "P='podman --root $BOX/root --runroot $BOX/run --runtime $BIN'; \$P pod create --name two >/dev/null && \$P run -d --pod two $A nc -lk -p 81 -e echo hello >/dev/null && sleep 0.5 && \$P run --rm --pod two $A nc 127.0.0.1 81 </dev/null | grep hello; r=\$?; \$P pod rm -f -t 0 two; exit \$r"
echo; echo "$((RAN-BAD)) of $RAN passed"; [ $BAD = 0 ]
