#!/bin/bash
# Gives the same commands to Bloodman, Docker and Podman, and compares what they answer.
# usage: e2e/compare.sh path/to/bloodman   (as root, with Docker's programs, Podman and runc installed)
# Docker's answer is the measure. Podman's is there to show where the two differ themselves.
set -u
BOX=$(mktemp -d /tmp/bloodman-compare.XXXX); mkdir "$BOX/vol"; echo shared >"$BOX/vol/f"
BM=$(realpath "$1"); export BLOODMAN_DATA=$BOX/bloodman; A=docker.io/library/alpine
dockerd --data-root "$BOX/data" --exec-root "$BOX/exec" -H "unix://$BOX/s" -p "$BOX/pid" --bip 172.31.78.1/24 >"$BOX/log" 2>&1 & DAEMON=$!
engine() { case $1 in
  bloodman) shift; "$BM" "$@";;
  docker) shift; command docker -H "unix://$BOX/s" "$@";;
  podman) shift; command podman --root "$BOX/proot" --runroot "$BOX/prun" --cgroup-manager cgroupfs --runtime runc "$@";; esac; }
cd "$BOX"
trap 'engine podman rm -af -t 0 >/dev/null 2>&1; kill $DAEMON; wait $DAEMON 2>/dev/null; echo "data is in $BOX"' EXIT
for _ in $(seq 100); do engine docker info >/dev/null 2>&1 && break; sleep 0.2; done
for e in bloodman docker podman; do engine $e pull $A >/dev/null 2>&1 || { echo "$e cannot pull"; exit 2; }; done
DIGEST=$(engine docker images --digests | grep -o 'sha256:[0-9a-f]*' | head -1)
RAN=0; BAD=0
# same NAME SCRIPT: SCRIPT calls e for the engine. What it prints, and its exit code, should be the same.
same() {
  RAN=$((RAN+1))
  for how in bloodman docker podman; do
    ( cd "$BOX/vol"; e() { engine $how "$@"; }; export -n BOX; eval "$2"; echo "exit $?" ) >"$BOX/$how.txt" 2>/dev/null </dev/null &
  done; wait $(jobs -p | grep -v "^$DAEMON$")
  local b d p; b=$(tr -d '\r' <"$BOX/bloodman.txt"); d=$(tr -d '\r' <"$BOX/docker.txt"); p=$(tr -d '\r' <"$BOX/podman.txt")
  local note=""; [ "$p" = "$d" ] || note="   (Podman differs from Docker)"
  if [ "$b" = "$d" ]; then echo "ok    $1$note"; else BAD=$((BAD+1)); echo "FAIL  $1$note"; echo "  docker:   ${d:0:500}"; echo "  bloodman: ${b:0:500}"; echo "  podman:   ${p:0:500}"; fi
}
same "output and exit code" "e run --rm $A sh -c 'echo out; exit 7'"
same "errors on their own stream" "e run --rm $A sh -c 'echo err >&2' 2>&1 >/dev/null"
same "input" "echo typed | e run --rm -i $A cat"
same "environment" "HERE=x; export HERE; e run --rm -e A=b -e HERE $A sh -c 'echo \$A \$HERE \$PATH \$HOME'"
same "user" "e run --rm -u 1000:50 $A id"
same "user by name" "e run --rm -u nobody $A id"
same "working directory" "e run --rm -w /made/up $A pwd"
same "entrypoint" "e run --rm --entrypoint echo $A one two"
same "hostname" "e run --rm --hostname boat $A hostname"
same "missing program" "e run --rm $A nothere"
same "not a program" "e run --rm $A /etc/passwd"
same "missing image" "e run --rm docker.io/library/nothere-$$ true; test \$? = 125"
same "unknown option" "e run --nothere $A true"
same "capabilities" "e run --rm $A grep Cap /proc/self/status"
same "capabilities chosen" "e run --rm --cap-drop ALL --cap-add NET_ADMIN --cap-add cap_chown $A grep Cap /proc/self/status"
same "no new privileges" "e run --rm --security-opt no-new-privileges $A grep NoNew /proc/self/status"
same "security filter" "e run --rm $A sh -c 'grep Seccomp: /proc/self/status; unshare -m true; echo \$?'"
same "read-only root" "e run --rm --read-only $A touch /x"
same "volume" "e run --rm -v \$PWD:/v $A cat /v/f"
same "volume from here" "e run --rm -v ./:/v $A cat /v/f"
same "read-only volume" "e run --rm -v \$PWD:/v:ro $A touch /v/g"
same "one file as a volume" "e run --rm -v \$PWD/f:/etc/f $A cat /etc/f"
same "named volume" "e run --rm -v keep:/v $A sh -c 'echo kept >/v/a'; e run --rm -v keep:/v $A cat /v/a"
same "memory limit" "e run --rm -m 64m $A sh -c 'cat /sys/fs/cgroup/memory/memory.limit_in_bytes 2>/dev/null || cat /sys/fs/cgroup/memory.max'"
same "CPU limit" "e run --rm --cpus 1.5 $A sh -c 'cat /sys/fs/cgroup/cpu/cpu.cfs_quota_us 2>/dev/null || cat /sys/fs/cgroup/cpu.max'"
same "process limit" "e run --rm --pids-limit 50 $A sh -c 'cat /sys/fs/cgroup/pids/pids.max 2>/dev/null || cat /sys/fs/cgroup/pids.max'"
same "no network" "e run --rm --network none $A sh -c 'ls /sys/class/net'"
same "host network" "e run --rm --network host $A readlink /proc/self/ns/net"
same "one address" "e run --rm $A sh -c 'ip -4 -o addr show eth0 | wc -l'"
same "first process" "e run --rm --init $A sh -c 'echo \$\$ | grep -vx 1 >/dev/null; echo \$?'"
same "terminal" "e run --rm -t $A tty"
same "devices" "e run --rm $A sh -c 'ls /dev | tr \"\\n\" \" \"'"
same "hidden files" "e run --rm $A sh -c 'wc -c </proc/kcore; ls /sys/firmware'"
same "detached" "e run -d --name box $A sleep 300 | wc -c; e ps -q | wc -l"
same "exec" "e exec box echo hello"
same "exec: user, place, environment" "e exec -u 5 -w /tmp -e A=b box sh -c 'id -u; pwd; echo \$A'"
same "exec exit code" "e exec box sh -c 'exit 9'"
same "exec of nothing" "e exec box nothere >/dev/null"
same "exec with input" "echo typed | e exec -i box cat"
same "a name only once" "e run -d --name box $A true"
same "remove while it runs" "e rm box"
same "pause" "e pause box >/dev/null; e exec box true; e unpause box"
same "stop and start keep files" "e exec box touch /kept; e stop -t 1 box; e start box; e exec box ls /kept"
same "kill" "e kill box; sleep 0.5; e ps -q | wc -l; e ps -aq | wc -l"
same "remove" "e rm box; e ps -aq | wc -l"
same "logs" "e run -d --name talk $A sh -c 'echo one; echo two >&2; echo three' >/dev/null; sleep 1; e logs talk; e logs talk 2>&1 >/dev/null; e rm talk"
same "logs of nothing" "e logs nothere"
same "stop ends politely" "e run -d --name term $A sh -c 'trap \"echo bye; exit 3\" TERM; while true; do sleep 0.1; done' >/dev/null; sleep 0.7; e stop -t 5 term; e logs term; e rm term"
same "remove by force" "e run -d --name ff $A sleep 300 >/dev/null; e rm -f ff; e ps -aq | wc -l"
same "create, then start" "e create --name cc $A echo later >/dev/null; e start cc; sleep 1; e logs cc; e rm cc"
same "create, then start, attached" "e create --name c2 $A sh -c 'exit 4' >/dev/null; e start -a c2; echo \$?; e rm c2"
same "copy a file" "e create --name cp1 $A true >/dev/null; e cp f cp1:/f && e cp cp1:/f - | tar xO; e rm cp1"
same "environment from a file" "echo Z=9 >env.\$how; e run --rm --env-file env.\$how $A sh -c 'echo \$Z'"
same "temporary file system" "e run --rm --tmpfs /t $A sh -c 'grep -c \" /t tmpfs\" /proc/mounts'"
same "label" "e run --rm --label a=b $A true"
same "wait" "e run -d --name ww $A sh -c 'sleep 0.5; exit 6' >/dev/null; e wait ww; e rm ww"
same "restart" "e run -d --name rr $A sleep 300 >/dev/null; e restart -t 0 rr; e rm -f rr"
same "top" "e run -d --name tt $A sleep 300 >/dev/null; e top tt | grep -c 'sleep 300'; e rm -f tt"
same "extra host" "e run --rm --add-host far:1.2.3.4 $A grep -c 1.2.3.4 /etc/hosts"
same "name server" "e run --rm --dns 9.9.9.9 $A grep ^nameserver /etc/resolv.conf"
same "open files limit" "e run --rm --ulimit nofile=100:200 $A sh -c 'ulimit -n; ulimit -Hn'"
same "one more device" "e run --rm --device /dev/fuse $A ls /dev/fuse"
same "privileged" "e run --rm --privileged $A grep CapEff /proc/self/status"
same "image by digest" "e run --rm $A@$DIGEST echo hi"
same "remove an image" "e rmi $A >/dev/null; e images -q | wc -l"
echo; echo "$((RAN-BAD)) of $RAN answers are the same as Docker's"; [ $BAD = 0 ]
