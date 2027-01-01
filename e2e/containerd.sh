#!/bin/bash
# Runs the same containers under containerd with runc and with Bloodman, and compares what both answer.
# usage: e2e/containerd.sh path/to/bloodman   (as root, with containerd and ctr; with crictl and CNI plugins also as Kubernetes does)
# With DRIVER=systemd, systemd makes the cgroups, as in a usual Kubernetes node with cgroup version 2.
set -u; DRIVER=${DRIVER:-}; SD=false; [ "$DRIVER" = systemd ] && SD=true
BOX=$(mktemp -d /tmp/bloodman-containerd.XXXX); BAD=0; RAN=0
BIN=$BOX/bloodman-runc; ln -s "$(realpath "$1")" "$BIN"; mkdir "$BOX/vol" "$BOX/cni"
S=$BOX/sock; A=docker.io/library/alpine:latest; PAUSE=docker.io/rancher/mirrored-pause:3.6
cat >"$BOX/config.toml" <<T
version = 3
root = "$BOX/root"
state = "$BOX/state"
[grpc]
address = "$S"
[plugins.'io.containerd.cri.v1.runtime']
restrict_oom_score_adj = true
[plugins.'io.containerd.cri.v1.runtime'.cni]
bin_dirs = ["/usr/lib/cni", "/opt/cni/bin"]
conf_dir = "$BOX/cni"
[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.runc]
runtime_type = "io.containerd.runc.v2"
[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.runc.options]
SystemdCgroup = $SD
[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.bloodman]
runtime_type = "io.containerd.runc.v2"
[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.bloodman.options]
BinaryName = "$BIN"
SystemdCgroup = $SD
[plugins.'io.containerd.cri.v1.images'.pinned_images]
sandbox = "$PAUSE"
T
cat >"$BOX/cni/10-t.conflist" <<T
{"cniVersion":"1.0.0","name":"t","plugins":[{"type":"bridge","bridge":"bmtest0","isGateway":true,"ipMasq":true,"ipam":{"type":"host-local","dataDir":"$BOX/ipam","ranges":[[{"subnet":"10.214.0.0/24"}]]}},{"type":"loopback"}]}
T
containerd -c "$BOX/config.toml" >"$BOX/log" 2>&1 & DAEMON=$!
trap 'kill $DAEMON; wait $DAEMON 2>/dev/null; ip link del bmtest0 2>/dev/null; echo "daemon data is in $BOX"' EXIT
c() { ctr -a "$S" "$@"; }
for _ in $(seq 100); do c version >/dev/null 2>&1 && break; sleep 0.1; done
c image pull --hosts-dir /nonexistent $A >"$BOX/pull" 2>&1 || c image pull $A >"$BOX/pull" 2>&1 || { tail -3 "$BOX/pull"; exit 2; }
N=0
by() { $SD && echo "--runc-systemd-cgroup --cgroup machine.slice:bm:$1"; }
same() {
  local name=$1 a b ra rb; shift; RAN=$((RAN+1)); N=$((N+1))
  local opts=(); while [ "$1" != -- ]; do opts+=("$1"); shift; done; shift
  a=$(echo typed | timeout 30 ctr -a "$S" run --rm --runc-binary runc $(by "r$N") "${opts[@]}" $A "r$N" "$@" 2>"$BOX/ae"); ra=$?
  b=$(echo typed | timeout 30 ctr -a "$S" run --rm --runc-binary "$BIN" $(by "b$N") "${opts[@]}" $A "b$N" "$@" 2>"$BOX/be"); rb=$?
  if [ "$a" = "$b" ] && [ $ra = $rb ]; then echo "ok    $name"; else
    BAD=$((BAD+1)); echo "FAIL  $name"; echo "  runc     ($ra): ${a:0:600} $(head -c 300 "$BOX/ae")"; echo "  bloodman ($rb): ${b:0:600} $(head -c 300 "$BOX/be")"; fi
}
check() { local name=$1; shift; RAN=$((RAN+1)); if "$@" >"$BOX/out" 2>&1; then echo "ok    $name"; else BAD=$((BAD+1)); echo "FAIL  $name"; head -c 900 "$BOX/out"; fi; }
same "output and exit code" -- sh -c 'echo out; exit 7'
same "capabilities" -- grep -E 'Cap|NoNew|Seccomp:' /proc/self/status
same "seccomp" --seccomp -- sh -c 'grep Seccomp: /proc/self/status; unshare -m true; echo $?'
same "user" --user 1000:1000 -- id
same "devices" -- sh -c 'ls -l /dev | awk "{print \$1,\$3,\$4,\$5,\$6,\$NF}" | grep -v -e total -e pts -e shm -e mqueue'
same "mounts" -- sh -c 'awk "{print \$2,\$3}" /proc/mounts | grep -v "^/ " | sort'
same "read-only root" --read-only -- touch /x
same "volume" --mount "type=bind,src=$BOX/vol,dst=/b,options=rbind:rw" -- sh -c 'echo hi > /b/f; cat /b/f'
same "memory limit" --memory-limit 67108864 -- sh -c 'cat /sys/fs/cgroup/memory/memory.limit_in_bytes 2>/dev/null || cat /sys/fs/cgroup/memory.max'
same "host network" --net-host -- readlink /proc/self/ns/net
same "environment and directory" --env A=b --cwd /tmp -- sh -c 'echo $A; pwd'
same "missing program" -- nosuch
same "signal exit" -- sh -c 'kill -9 $$'
check "start detached" c run -d --runc-binary "$BIN" $(by box) $A box sleep 300
check "exec" sh -c "ctr -a $S task exec --exec-id e1 box echo hello | grep hello"
check "exec gives its exit code" sh -c "ctr -a $S task exec --exec-id e2 box sh -c 'exit 9'; test \$? = 9"
check "pause" c task pause box
check "paused is seen" sh -c "ctr -a $S task ls | grep PAUSED"
check "resume" c task resume box
check "metrics" sh -c "ctr -a $S task metrics box | grep -i memory"
check "processes" c task ps box
check "kill" c task kill -s SIGKILL box
check "gone" sh -c "for i in 1 2 3 4 5 6 7 8 9; do ctr -a $S task ls | grep -q STOPPED && exit 0; sleep 0.2; done; exit 1"
check "remove" sh -c "ctr -a $S task rm box; ctr -a $S container rm box"
if command -v crictl >/dev/null; then
  # As Kubernetes uses it: a pod, and a container in it, over the CRI.
  k() { crictl -r "unix://$S" -t 20s "$@"; }
  echo '{"metadata":{"name":"pod","namespace":"d","uid":"u1","attempt":1},"log_directory":"'$BOX'/logs","linux":{'$($SD && echo '"cgroup_parent":"kubepods-pod1.slice"')'}}' >"$BOX/pod.json"
  echo '{"metadata":{"name":"web"},"image":{"image":"'$A'"},"command":["sh","-c","echo started; sleep 300"],"log_path":"web.log","linux":{"resources":{"memory_limit_in_bytes":67108864}}}' >"$BOX/web.json"
  c -n k8s.io image pull $A >/dev/null 2>&1
  for how in runc bloodman; do
    sed -i 's/"name":"pod[a-z-]*"/"name":"pod-'$how'"/' "$BOX/pod.json"
    pod=$(k runp -r $how "$BOX/pod.json" 2>"$BOX/out") || { echo "FAIL  pod with $how"; tail -c 400 "$BOX/out"; RAN=$((RAN+1)); BAD=$((BAD+1)); continue; }
    web=$(k create "$pod" "$BOX/web.json" "$BOX/pod.json") && k start "$web" >/dev/null
    check "Kubernetes pod with $how: exec" sh -c "crictl -t 20s -r unix://$S exec $web echo hello | grep hello"
    check "Kubernetes pod with $how: log" sh -c "for i in 1 2 3 4 5; do crictl -t 20s -r unix://$S logs $web | grep started && exit 0; sleep 0.2; done; exit 1"
    check "Kubernetes pod with $how: address" sh -c "crictl -t 20s -r unix://$S exec $web ip -4 addr show eth0 | grep 10.214.0"
    check "Kubernetes pod with $how: stats" sh -c "crictl -t 20s -r unix://$S stats $web | grep web"
    $SD && check "Kubernetes pod with $how: systemd has its scope and limit" sh -c "systemctl show cri-containerd-$web.scope -p MemoryMax -p Slice | tr '\n' ' ' | grep 'Slice=kubepods-pod1.slice MemoryMax=67108864'"
    check "Kubernetes pod with $how: stop" k stop -t 1 "$web"
    check "Kubernetes pod with $how: remove" sh -c "crictl -t 20s -r unix://$S rm $web && crictl -t 20s -r unix://$S stopp $pod && crictl -t 20s -r unix://$S rmp $pod"
  done
fi
echo; echo "$((RAN-BAD)) of $RAN passed"; [ $BAD = 0 ]
