#!/bin/bash
# Checks that systemd knows a container's limits and keeps them, with Docker, runc and Bloodman.
# usage: e2e/systemd.sh path/to/bloodman   (as root, where systemd runs with cgroup version 2, and Docker uses its systemd driver)
set -u
BOX=$(mktemp -d /tmp/bloodman-systemd.XXXX); BAD=0; RAN=0; BM=$(realpath "$1"); ln -s "$BM" "$BOX/bloodman-runc"
dockerd --data-root "$BOX/data" --exec-root "$BOX/exec" -H "unix://$BOX/s" -p "$BOX/pid" --bip 172.31.78.1/24 --exec-opt native.cgroupdriver=systemd \
  --add-runtime "bloodman=$BOX/bloodman-runc" >"$BOX/log" 2>&1 & DAEMON=$!
trap 'kill $DAEMON; wait $DAEMON 2>/dev/null; echo "daemon data is in $BOX"' EXIT
d() { docker -H "unix://$BOX/s" "$@"; }
for _ in $(seq 600); do d info >/dev/null 2>&1 && break; sleep 0.2; done
d pull -q alpine >/dev/null || { echo "cannot pull alpine"; exit 2; }
# same NAME COMMANDS: the commands, with $R for the runtime and $N for a container's name, must print the same with both.
# IDs are hidden before names, because an ID can hold a name such as b14 by chance.
same() { RAN=$((RAN+1)); local a b; a=$(R=runc N=r$RAN; eval "$2" 2>&1 | sed "s/[0-9a-f]\{64\}/ID/g; s/r$RAN/NAME/g"); b=$(R=bloodman N=b$RAN; eval "$2" 2>&1 | sed "s/[0-9a-f]\{64\}/ID/g; s/b$RAN/NAME/g")
  if [ "$a" = "$b" ]; then echo "ok    $1"; else BAD=$((BAD+1)); printf 'FAIL  %s\n  runc:     %s\n  bloodman: %s\n' "$1" "$a" "$b"; fi; }
unit() { echo "docker-$(d inspect -f '{{.Id}}' "$1").scope"; }
known() { systemctl show "$(unit "$1")" -p MemoryMax -p MemorySwapMax -p MemoryLow -p CPUWeight -p CPUQuotaPerSecUSec -p CPUQuotaPeriodUSec -p TasksMax -p AllowedCPUs -p Delegate -p Slice -p ActiveState -p DefaultDependencies; }
files() { d exec "$1" sh -c 'cd /sys/fs/cgroup; for f in memory.max memory.swap.max memory.low cpu.weight cpu.max pids.max cpuset.cpus cgroup.controllers; do echo "$f $(cat $f)"; done'; }
LIMITS="-m 64m --memory-reservation 32m --memory-swap 96m --cpus 0.33 --cpu-shares 512 --pids-limit 50 --cpuset-cpus 0"
start() { d run -d --name "$N" --runtime "$R" $LIMITS alpine sleep 1000 >/dev/null; }
end() { d rm -f "$N" >/dev/null; }
same "the kernel's limits" 'start; files $N; end'
same "systemd's view of them" 'start; known $N; end'
same "limits outlive a reload of systemd" 'start; systemctl daemon-reload; files $N; end'
same "limits outlive another unit with more controllers" 'start; systemd-run -q --scope -p MemoryMax=50M true; files $N; end'
# runc does not tell systemd when swap is changed to none, and a reload brings the old allowance back. So some is left here.
same "changed limits, and a reload" 'start; d update -m 80m --memory-swap 100m --pids-limit 60 --cpus 1 $N >/dev/null; systemctl daemon-reload; files $N; known $N; end'
same "no limits" 'LIMITS=; start; files $N; known $N; end'
same "restarted, the same name is used again" 'start; for i in 1 2 3; do d restart -t 0 $N >/dev/null; done; files $N; end'
# When the container ends before Docker has read the kernel's count, Docker says false, with runc too. That was 4 in 10 with runc and 3 in 10 with Bloodman, of 760 each on GitHub's machines. So it gets 12 tries to say true.
same "killed for memory, started again" 'for i in $(seq 12); do d rm -f $N >/dev/null 2>&1; d run --name $N --runtime $R -m 16m --memory-swap 16m alpine tail /dev/zero; code=$?; oom=$(d inspect -f "{{.State.OOMKilled}}" $N); [ "$oom" = true ] && break; done; echo $code $oom; d start $N >/dev/null; d wait $N; end'
same "pause and resume" 'start; d pause $N >/dev/null; d inspect -f "{{.State.Status}}" $N; d unpause $N >/dev/null; d exec $N echo on; end'
same "the cgroup seen inside" 'd run --rm --runtime $R alpine cat /proc/self/cgroup; d run --rm --runtime $R alpine grep cgroup /proc/mounts'
same "the host's cgroups on request" 'd run --rm --cgroupns host --runtime $R alpine cat /proc/self/cgroup'
same "a slice of its own" 'd run --rm --cgroup-parent my-work.slice --cgroupns host --runtime $R alpine cat /proc/self/cgroup'
# With a first process that ends when it is told to. Without one, systemd waits for 90 seconds.
same "systemd stops the scope" 'd run -d --init --name $N --runtime $R alpine sleep 1000 >/dev/null; systemctl stop $(unit $N) 2>/dev/null; d wait $N; end'
sleep 1
same "no scope is left" 'systemctl list-units --all --no-legend "docker-*.scope" | wc -l'
echo; echo "$((RAN-BAD)) of $RAN are the same"; [ $BAD = 0 ]
