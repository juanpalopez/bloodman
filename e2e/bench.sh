#!/bin/bash
# Measures Bloodman beside Docker, Podman and containerd on this machine.
# usage: e2e/bench.sh path/to/bloodman [PART ...]   (as root, with all of them, runc and hyperfine installed)
# Parts: runtime run exec many memory port pull. Run nothing else meanwhile.
BM=$(realpath "$1"); shift; PARTS=${*:-runtime run exec many memory port pull}
BOX=$(mktemp -d /tmp/bloodman-bench.XXXX); export BLOODMAN_DATA=$BOX/bloodman; A=docker.io/library/alpine
ln -s "$BM" "$BOX/bloodman-runc"
dockerd --data-root "$BOX/data" --exec-root "$BOX/exec" -H "unix://$BOX/s" -p "$BOX/pid" --bip 172.31.79.1/24 --add-runtime "bloodman=$BOX/bloodman-runc" >"$BOX/log" 2>&1 & DAEMON=$!
B="$BM"; D="docker -H unix://$BOX/s"; P="podman --root $BOX/proot --runroot $BOX/prun --cgroup-manager cgroupfs --runtime runc"
PB="podman --root $BOX/proot --runroot $BOX/prun --cgroup-manager cgroupfs --runtime $BOX/bloodman-runc"
trap '$P rm -af -t 0 >/dev/null 2>&1; for c in $($B ps -q); do $B rm -f $c; done >/dev/null; kill $DAEMON; wait $DAEMON 2>/dev/null; echo "data is in $BOX"' EXIT
for _ in $(seq 100); do $D info >/dev/null 2>&1 && break; sleep 0.2; done
for e in "$B" "$D" "$P"; do $e pull $A >/dev/null 2>&1; done
has() { [[ " $PARTS " == *" $1 "* ]]; }
fine() { hyperfine -N --warmup 3 --runs "${RUNS:-30}" --export-json "$BOX/$1.json" "${@:2}" >/dev/null 2>"$BOX/$1.err" || cat "$BOX/$1.err"
  python3 -I -c 'import json,sys
for r in json.load(open(sys.argv[1]))["results"]: print("  %-34s median %6.1f ms   (%.1f to %.1f)" % (r["command"], r["median"]*1e3, r["min"]*1e3, r["max"]*1e3))' "$BOX/$1.json"; }
if has runtime; then
  mkdir -p "$BOX/b/rootfs"; c=$($D create $A); $D export "$c" | tar x -C "$BOX/b/rootfs"; $D rm "$c" >/dev/null
  (cd "$BOX/b" && runc spec && sed -i 's/"terminal": true/"terminal": false/; s@"sh"@"/bin/busybox", "true"@' config.json)
  echo "A container from a bundle, started and ended (the runtime alone)"; cd "$BOX/b"
  fine runtime -n runc "runc run x1" -n bloodman "$BOX/bloodman-runc run x2"; cd /
fi
if has run; then
  echo "run --rm alpine true, without a network"
  fine run0 -n bloodman "$B run --rm --network none $A true" -n docker "$D run --rm --network none $A true" -n "docker with bloodman as runtime" "$D run --rm --runtime bloodman --network none $A true" \
    -n podman "$P run --rm --network none $A true" -n "podman with bloodman as runtime" "$PB run --rm --network none $A true"
  echo "run --rm alpine true, with its usual network"
  fine run1 -n bloodman "$B run --rm $A true" -n docker "$D run --rm $A true" -n podman "$P run --rm $A true"
fi
if has exec; then
  for e in "$B" "$D" "$P"; do $e run -d --name box $A sleep 1000 >/dev/null; done
  echo "exec true in a running container"
  fine exec -n bloodman "$B exec box true" -n docker "$D exec box true" -n podman "$P exec box true"
  for e in "$B" "$D" "$P"; do $e rm -f box >/dev/null 2>&1; done
fi
now() { date +%s%N; }
if has many; then
  echo "20 containers at once, run --rm alpine true, until the last has ended (median of 5)"
  for n in bloodman docker podman; do case $n in bloodman) e=$B;; docker) e=$D;; podman) e=$P;; esac
    for _ in 1 2 3 4 5; do s=$(now); for _ in $(seq 20); do $e run --rm $A true & done; wait $(jobs -p | grep -v "^$DAEMON$"); echo $(( ($(now)-s)/1000000 )); done 2>"$BOX/many-$n.err" | sort -n | sed -n 3p | sed "s/^/  $(printf %-10s $n) /; s/$/ ms/"
    [ -s "$BOX/many-$n.err" ] && head -2 "$BOX/many-$n.err"
  done
fi
if has memory; then
  pss() { local t=0 p v; for p in "$@"; do v=$(awk '/^Pss:/ { print $2 }' /proc/$p/smaps_rollup 2>/dev/null); t=$((t+${v:-0})); done; echo $((t/1024)); }
  docker_all() { echo $DAEMON; pgrep -f "$BOX/exec/containerd" ; }
  echo "Memory of the engine itself (proportional share, MB): with no container, and with 10 idle ones"
  idle=$(pss $(docker_all | sort -u)); for i in $(seq 10); do $D run -d --name m$i $A sleep 1000 >/dev/null; done; sleep 2
  echo "  docker     $idle   $(pss $( (docker_all; pgrep -f "containerd-shim.*$BOX") | sort -u))"; for i in $(seq 10); do $D rm -f m$i >/dev/null; done
  for i in $(seq 10); do $B run -d --name m$i $A sleep 1000 >/dev/null; done; sleep 1
  echo "  bloodman   0   $(pss $($B inspect m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 | sed -n 's/.*"keeper": \([0-9]*\).*/\1/p'))"; for i in $(seq 10); do $B rm -f m$i >/dev/null; done
  for i in $(seq 10); do $P run -d --name m$i $A sleep 1000 >/dev/null; done; sleep 1
  echo "  podman     0   $(pss $(pgrep -f "conmon.*$BOX") $(pgrep -x netavark) $(pgrep -x aardvark-dns))"; $P rm -af -t 0 >/dev/null 2>&1
fi
if has port; then
  echo "4 GB out of a container through a published port (median of 5)"
  port=18100; I=docker.io/library/python:3.13-slim
  SEND='import socket
s=socket.create_server(("",80)); c,_=s.accept(); b=bytes(1<<20)
for _ in range(4000): c.sendall(b)
c.shutdown(1); c.recv(1)'
  for e in "$B" "$D" "$P"; do $e pull $I >/dev/null 2>&1; done
  for n in bloodman docker podman; do case $n in bloodman) e=$B;; docker) e=$D;; podman) e=$P;; esac
    for _ in 1 2 3 4 5; do port=$((port+1)); $e run -d --name port -p 127.0.0.1:$port:80 $I python3 -c "$SEND" >/dev/null; sleep 1
      s=$(now); got=$(python3 -I -c 'import socket,sys
c=socket.create_connection(("127.0.0.1",int(sys.argv[1]))); n=0; b=bytearray(1<<20)
while True:
    k=c.recv_into(b)
    if not k: break
    n+=k
print(n)' $port); echo "$(( ($(now)-s)/1000000 )) $got"; $e rm -f port >/dev/null 2>&1; done | sort -n | sed -n 3p | awk -v n=$n '{ printf "  %-10s %.2f GB/s   (%s bytes)\n", n, $2/1e6/$1, $2 }'
  done
fi
if has pull; then
  I=docker.io/library/python:3.13-slim
  echo "pull python:3.13-slim, from Docker Hub over this machine's connection (median of 3, taken in turn)"
  for _ in 1 2 3; do for n in bloodman docker podman; do case $n in bloodman) e=$B;; docker) e=$D;; podman) e=$P;; esac
    s=$(now); $e pull $I >/dev/null 2>&1; echo "$(( ($(now)-s)/1000000 ))" >>"$BOX/pull-$n"; $e rmi $I >/dev/null 2>&1; done; done
  for n in bloodman docker podman; do echo "  $(printf %-10s $n) $(sort -n "$BOX/pull-$n" | sed -n 2p) ms   ($(tr '\n' ' ' <"$BOX/pull-$n"))"; done
fi
