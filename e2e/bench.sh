#!/bin/bash
# Measures Bloodman beside Docker, Podman and containerd on this machine.
# usage: e2e/bench.sh path/to/bloodman [PART ...]   (as root, with all of them, runc and hyperfine installed)
# Parts: runtime run net exec many memory port pull. Run nothing else meanwhile.
# Everything is measured in ROUNDS rounds, and the order of the programs moves on by one in each. Prints
# the median, the middle half and the extremes; every single value goes to the file RAW, a JSON object a line.
BM=$(realpath "$1"); shift; PARTS=${*:-runtime run net exec many memory port pull}
BOX=$(mktemp -d /tmp/bloodman-bench.XXXX); export BLOODMAN_DATA=$BOX/bloodman; A=docker.io/library/alpine; AC=$A:latest
ROUNDS=${ROUNDS:-3}; RAW=${RAW:-$BOX/raw.jsonl}
ln -s "$BM" "$BOX/bloodman-runc"
start_docker() { dockerd --data-root "$BOX/data" --exec-root "$BOX/exec" -H "unix://$BOX/s" -p "$BOX/pid" --bip 172.31.79.1/24 --add-runtime "bloodman=$BOX/bloodman-runc" >>"$BOX/log" 2>&1 & DAEMON=$!; }
start_docker
printf 'version = 3\nroot = "%s/croot"\nstate = "%s/cstate"\n[grpc]\naddress = "%s/cs"\n' "$BOX" "$BOX" "$BOX" >"$BOX/containerd.toml"
export CONTAINERD_SUPPRESS_DEPRECATION_WARNINGS=true
start_containerd() { containerd -c "$BOX/containerd.toml" >>"$BOX/clog" 2>&1 & CD=$!; }
start_containerd
C="ctr -a $BOX/cs"; B="$BM"; D="docker -H unix://$BOX/s"; P="podman --root $BOX/proot --runroot $BOX/prun --cgroup-manager cgroupfs --runtime runc"
PB="podman --root $BOX/proot --runroot $BOX/prun --cgroup-manager cgroupfs --runtime $BOX/bloodman-runc"
trap '$P rm -af -t 0 >/dev/null 2>&1; for c in $($B ps -q); do $B rm -f $c; done >/dev/null; kill $DAEMON $CD; wait $DAEMON $CD 2>/dev/null; echo "data is in $BOX"' EXIT
for _ in $(seq 100); do $D info >/dev/null 2>&1 && break; sleep 0.2; done
for e in "$B" "$D" "$P"; do $e pull $A >/dev/null 2>&1 || { echo "cannot pull with $e"; exit 2; }; done
for _ in $(seq 50); do $C version >/dev/null 2>&1 && break; sleep 0.2; done; $C image pull $AC >/dev/null 2>&1 || { echo "cannot pull with ctr"; exit 2; }
has() { [[ " $PARTS " == *" $1 "* ]]; }
# show TEST UNIT FILE: FILE has lines "PROGRAM<tab>VALUE".
show() { python3 -I -c 'import json,sys,statistics as st
test,unit,path,raw=sys.argv[1:]; all={}
for l in open(path):
    k,v=l.rstrip("\n").split("\t"); all.setdefault(k,[]).append(float(v))
for k in sorted(all):
    v=sorted(all[k]); q=st.quantiles(v,n=4,method="inclusive") if len(v)>1 else v*3
    print("  %-32s median %8.2f %-4s  half in %.2f to %.2f   all in %.2f to %.2f   n=%d" % (k,st.median(v),unit,q[0],q[2],v[0],v[-1],len(v)))
    open(raw,"a").write(json.dumps({"test":test,"program":k,"unit":unit,"values":all[k]})+"\n")' "$1" "$2" "$3" "$RAW"; }
# fine TEST NAME COMMAND NAME COMMAND...
fine() {
  local test=$1 all=("${@:2}") i; : >"$BOX/$test.tsv"
  for i in $(seq "$ROUNDS"); do
    local args=(); for ((k=0; k<${#all[@]}; k+=2)); do args+=(-n "${all[k]}" "${all[k+1]}"); done
    hyperfine -N --warmup 3 --runs "${RUNS:-20}" --export-json "$BOX/$test.json" "${args[@]}" >/dev/null 2>"$BOX/$test.err" || { cat "$BOX/$test.err"; return; }
    python3 -I -c 'import json,sys
for r in json.load(open(sys.argv[1]))["results"]:
    for t in r["times"]: print("%s\t%.3f" % (r["command"], t*1e3))' "$BOX/$test.json" >>"$BOX/$test.tsv"
    all=("${all[@]:2}" "${all[@]:0:2}")
  done; show "$test" ms "$BOX/$test.tsv"; }
engine() { case $1 in bloodman) echo "$B";; docker) echo "$D";; podman) echo "$P";; containerd) echo "$C";; esac; }
# turns TIMES: the engines' names, one a line, TIMES times, moving on by one in each round.
turns() { local o=(bloodman docker podman) i; for i in $(seq "$1"); do printf '%s\n' "${o[@]}"; o=("${o[@]:1}" "${o[0]}"); done; }
if has runtime; then
  mkdir -p "$BOX/b/rootfs"; c=$($D create $A); $D export "$c" | tar x -C "$BOX/b/rootfs"; $D rm "$c" >/dev/null
  (cd "$BOX/b" && runc spec && sed -i 's/"terminal": true/"terminal": false/; s@"sh"@"/bin/busybox", "true"@' config.json)
  echo "A container from a bundle, started and ended (the runtime alone)"; cd "$BOX/b"
  fine runtime runc "runc run x1" bloodman "$BOX/bloodman-runc run x2"; cd /
fi
if has run; then
  echo "run --rm alpine true, without a network"
  fine run0 bloodman "$B run --rm --network none $A true" docker "$D run --rm --network none $A true" "docker with bloodman as runtime" "$D run --rm --runtime bloodman --network none $A true" \
    podman "$P run --rm --network none $A true" "podman with bloodman as runtime" "$PB run --rm --network none $A true" \
    containerd "$C run --rm $AC x true" "containerd with bloodman" "$C run --rm --runc-binary $BOX/bloodman-runc $AC x true"
fi
if has net; then
  echo "run --rm alpine true, with its usual network"
  fine run1 bloodman "$B run --rm $A true" docker "$D run --rm $A true" podman "$P run --rm $A true"
fi
if has exec; then
  for e in "$B" "$D" "$P"; do $e run -d --name box $A sleep 1000 >/dev/null; done; $C run -d $AC box sleep 1000
  echo "exec true in a running container"
  fine exec bloodman "$B exec box true" docker "$D exec box true" podman "$P exec box true" containerd "$C task exec --exec-id e box true"
  $C task kill -s KILL box; sleep 0.5; $C container rm box
  for e in "$B" "$D" "$P"; do $e rm -f box >/dev/null 2>&1; done
fi
now() { date +%s%N; }
if has many; then
  echo "20 containers at once, run --rm alpine true, until the last has ended"; : >"$BOX/many.tsv"
  for n in $(turns "${MANY:-9}"); do e=$(engine $n); t=$(now); w=(); for _ in $(seq 20); do $e run --rm $A true 2>>"$BOX/many.err" & w+=($!); done
    for p in "${w[@]}"; do wait $p || echo "$n: a container failed" >>"$BOX/many.err"; done; printf '%s\t%d\n' $n $(( ($(now)-t)/1000000 )) >>"$BOX/many.tsv"; done
  show many ms "$BOX/many.tsv"; [ -s "$BOX/many.err" ] && sort "$BOX/many.err" | uniq -c | head -5
fi
if has memory; then
  pss() { local t=0 p v; for p in "$@"; do v=$(awk '/^Pss:/ { print $2 }' /proc/$p/smaps_rollup 2>/dev/null); t=$((t+${v:-0})); done; echo $((t/1024)); }
  docker_all() { echo $DAEMON; pgrep -f "$BOX/exec/containerd" ; }
  echo "Memory of the engine itself (proportional share): with no container, and with 10 idle ones"; : >"$BOX/mem0.tsv"; : >"$BOX/mem10.tsv"
  # Programs that run at the same time share their pages, so containerd is stopped while Docker, which has its own, is measured.
  m10="m1 m2 m3 m4 m5 m6 m7 m8 m9 m10"; kill $CD; wait $CD 2>/dev/null
  for _ in $(seq "$ROUNDS"); do
    printf 'docker\t%d\n' $(pss $(docker_all | sort -u)) >>"$BOX/mem0.tsv"
    for i in $m10; do $D run -d --name $i $A sleep 1000 >/dev/null; done; sleep 2
    printf 'docker\t%d\n' $(pss $( (docker_all; pgrep -f "containerd-shim.*$BOX/exec") | sort -u)) >>"$BOX/mem10.tsv"; $D rm -f $m10 >/dev/null
    for i in $m10; do $B run -d --name $i $A sleep 1000 >/dev/null; done; sleep 1
    printf 'bloodman\t%d\n' $(pss $($B inspect $m10 | sed -n 's/.*"keeper": \([0-9]*\).*/\1/p')) >>"$BOX/mem10.tsv"; $B rm -f $m10 >/dev/null
    for i in $m10; do $P run -d --name $i $A sleep 1000 >/dev/null; done; sleep 1
    printf 'podman\t%d\n' $(pss $(pgrep -f "conmon.*$BOX") $(pgrep -x netavark) $(pgrep -x aardvark-dns)) >>"$BOX/mem10.tsv"; $P rm -af -t 0 >/dev/null 2>&1
  done
  kill $DAEMON; wait $DAEMON 2>/dev/null
  for _ in $(seq "$ROUNDS"); do
    start_containerd; until $C version >/dev/null 2>&1; do sleep 0.1; done; sleep 1; printf 'containerd\t%d\n' $(pss $CD) >>"$BOX/mem0.tsv"
    for i in $m10; do $C run -d $AC $i sleep 1000; done; sleep 2
    printf 'containerd\t%d\n' $(pss $CD $(pgrep -f "containerd-shim.*$BOX/cs")) >>"$BOX/mem10.tsv"
    for i in $m10; do $C task kill -s KILL $i; done; sleep 1; for i in $m10; do $C container rm $i; done; kill $CD; wait $CD 2>/dev/null
  done; start_containerd; start_docker; for _ in $(seq 100); do $D info >/dev/null 2>&1 && break; sleep 0.2; done
  echo " none:"; show memory-0 MB "$BOX/mem0.tsv"; echo " ten:"; show memory-10 MB "$BOX/mem10.tsv"
fi
if has port; then
  echo "4 GB out of a container through a published port"; : >"$BOX/port.tsv"
  port=18100; I=docker.io/library/python:3.13-slim
  SEND='import socket
s=socket.create_server(("",80)); c,_=s.accept(); b=bytes(1<<20)
for _ in range(4000): c.sendall(b)
c.shutdown(1); c.recv(1)'
  for e in "$B" "$D" "$P"; do $e pull $I >/dev/null 2>&1; done
  for n in $(turns "${PORTS:-9}"); do e=$(engine $n); port=$((port+1)); $e run -d --name port -p 127.0.0.1:$port:80 $I python3 -c "$SEND" >/dev/null; sleep 1
    python3 -I -c 'import socket,sys,time
t=time.time(); c=socket.create_connection(("127.0.0.1",int(sys.argv[1]))); n=0; b=bytearray(1<<20)
while True:
    k=c.recv_into(b)
    if not k: break
    n+=k
assert n==4000<<20, n
print("%s\t%.3f" % (sys.argv[2], n/1e9/(time.time()-t)))' $port $n >>"$BOX/port.tsv"; $e rm -f port >/dev/null 2>&1; done
  show port GB/s "$BOX/port.tsv"
fi
if has pull; then
  I=docker.io/library/python:3.13-slim
  echo "pull python:3.13-slim, from Docker Hub over this machine's connection "; : >"$BOX/pull.tsv"
  for n in $(turns "${PULLS:-5}"); do e=$(engine $n); $e rmi $I >/dev/null 2>&1
    t=$(now); $e pull $I >/dev/null 2>&1 && printf '%s\t%d\n' $n $(( ($(now)-t)/1000000 )) >>"$BOX/pull.tsv"; $e rmi $I >/dev/null 2>&1; done
  show pull ms "$BOX/pull.tsv"
fi
