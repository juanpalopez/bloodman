#!/bin/bash
# Starts a Kubernetes cluster of one node with K3s, runs the same things in it with runc and with Bloodman, and
# compares what comes out.
# usage: e2e/kubernetes.sh out/bloodman K3S    (as root, with access to Docker Hub; K3S is its program)
#        CONFORMANCE=DIR RUNTIME=bloodman e2e/kubernetes.sh out/bloodman K3S
# The second one runs Kubernetes' own conformance tests, with RUNTIME (or runc) for every container of the cluster.
# DIR has the programs e2e.test and ginkgo, from kubernetes-test-linux-amd64.tar.gz of the same version. FOCUS and
# SKIP choose tests. MIRROR=yes gets their images from gcr.io, where they are published first.
# It leaves its files in /tmp/bloodman-k3s.*, and with KEEP=yes the cluster too.
set -u
BOX=$(mktemp -d /tmp/bloodman-k3s.XXXX); K3S=$(realpath "$2"); all=0; pass=0
ln -s "$(realpath "$1")" "$BOX/bloodman-runc"
mkdir -p "$BOX/data/agent/etc/containerd/config-v3.toml.d"
printf '%s\n' 'version = 3' "[plugins.'io.containerd.cri.v1.runtime'.containerd]" "default_runtime_name = '${RUNTIME:-runc}'" >"$BOX/data/agent/etc/containerd/config-v3.toml.d/default.toml"
# K3s uses systemd's cgroups when a service started it, and the runtime has to do the same.
unset INVOCATION_ID; SD=false
[ -d /run/systemd/system ] && [ -e /sys/fs/cgroup/cgroup.controllers ] && { SD=true; export INVOCATION_ID=bloodman-test; }
# The same file as in docs/kubernetes.md.
cat >"$BOX/data/agent/etc/containerd/config-v3.toml.d/bloodman.toml" <<T
version = 3

[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.bloodman]
runtime_type = "io.containerd.runc.v2"

[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.bloodman.options]
BinaryName = "$BOX/bloodman-runc"
SystemdCgroup = $SD
T
# A machine that is a container itself may not be allowed to lower the score the kernel kills by.
if ! sh -c 'echo -998 >/proc/self/oom_score_adj' 2>/dev/null; then
  printf '%s\n' 'version = 3' "[plugins.'io.containerd.cri.v1.runtime']" 'restrict_oom_score_adj = true' >"$BOX/data/agent/etc/containerd/config-v3.toml.d/score.toml"
fi
# With a web proxy set, the cluster must still reach itself directly.
own=$(ip -4 -o addr show scope global | awk '{sub("/.*", "", $4); printf ",%s", $4}')
export NO_PROXY="${NO_PROXY:-localhost,127.0.0.1}$own,10.42.0.0/16,10.43.0.0/16,.svc,.cluster.local"; export no_proxy=$NO_PROXY
[ -z "${MIRROR:-}" ] || cat >"$BOX/registries.yaml" <<'T'
mirrors:
  registry.k8s.io:
    endpoint: ["https://gcr.io", "https://registry-1.docker.io"]
    rewrite: {"^e2e-test-images/(.*)": "k8s-staging-e2e-test-images/$1", "^pause$": "rancher/mirrored-pause"}
T
touch "$BOX/registries.yaml"
OLD=(); [ -e /sys/fs/cgroup/cgroup.controllers ] || OLD=(--kubelet-arg=fail-cgroupv1=false)
"$K3S" server --data-dir "$BOX/data" --write-kubeconfig "$BOX/config" --disable traefik,metrics-server --disable-helm-controller --private-registry "$BOX/registries.yaml" "${OLD[@]}" >"$BOX/log" 2>&1 & SERVER=$!
# Pods go on without the server, so its own containers are ended one by one.
end() {
  [ -n "${KEEP:-}" ] && { echo "export KUBECONFIG=$BOX/config; server $SERVER"; return; }
  timeout 60 "$K3S" kubectl delete namespace with-runc with-bloodman --grace-period=1 >/dev/null 2>&1
  kill $SERVER; wait $SERVER 2>/dev/null
  for p in $(pgrep -f "containerd-shim.*/run/k3s/"); do kill "$p" 2>/dev/null; done
}
trap end EXIT
export KUBECONFIG=$BOX/config
k() { timeout 120 "$K3S" kubectl "$@"; }
for _ in $(seq 120); do k get nodes 2>/dev/null | grep -q ' Ready' && break; kill -0 $SERVER 2>/dev/null || break; sleep 1; done
k get nodes | grep -q ' Ready' || { tail -20 "$BOX/log"; echo "the cluster did not start"; exit 1; }
for _ in $(seq 60); do k -n kube-system get deployment coredns local-path-provisioner >/dev/null 2>&1 && break; sleep 1; done
k -n kube-system rollout status deployment/coredns deployment/local-path-provisioner --timeout 110s >/dev/null || { k -n kube-system get pods -o wide; exit 1; }
k get nodes -o jsonpath='{.items[0].status.nodeInfo.kubeletVersion} with {.items[0].status.nodeInfo.containerRuntimeVersion}{"\n"}'
if [ -n "${CONFORMANCE:-}" ]; then
  mkdir "$BOX/bin"; ln -s "$K3S" "$BOX/bin/kubectl"; export PATH=$BOX/bin:$PATH
  "$CONFORMANCE/ginkgo" --procs="${PROCS:-4}" --no-color --timeout=3h --focus="${FOCUS:-\\[Conformance\\]}" --skip="${SKIP:-\\[Serial\\]|\\[Disruptive\\]}" \
    "$CONFORMANCE/e2e.test" -- --kubeconfig="$KUBECONFIG" --provider=local --report-dir="$BOX/report" >"$BOX/tests" 2>&1; code=$?
  grep -E '^ *\[FAIL\]|^Ran |^(FAIL|SUCCESS)!' "$BOX/tests"; echo "everything is in $BOX/tests"; exit $code
fi
k apply -f - >/dev/null <<'Y'
{apiVersion: node.k8s.io/v1, kind: RuntimeClass, metadata: {name: bloodman}, handler: bloodman}
Y

things() { # RUNTIME CLASS: what to run
  cat <<Y
apiVersion: v1
kind: ConfigMap
metadata: {name: page}
data: {index.html: "version one"}
---
apiVersion: v1
kind: Secret
metadata: {name: key}
stringData: {word: hush}
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata: {name: disk}
spec: {accessModes: [ReadWriteOnce], resources: {requests: {storage: 10Mi}}}
---
apiVersion: v1
kind: Service
metadata: {name: web}
spec: {selector: {app: web}, ports: [{port: 80, targetPort: http}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: web}
spec:
  replicas: 3
  selector: {matchLabels: {app: web}}
  strategy: {rollingUpdate: {maxUnavailable: 0, maxSurge: 1}}
  template:
    metadata: {labels: {app: web}}
    spec:
      runtimeClassName: $1
      terminationGracePeriodSeconds: 8
      containers:
        - name: web
          image: nginx:alpine
          env: [{name: VERSION, value: one}]
          ports: [{name: http, containerPort: 80}]
          readinessProbe: {httpGet: {path: /, port: http}, periodSeconds: 1}
          livenessProbe: {exec: {command: [test, -e, /etc/nginx/nginx.conf]}, periodSeconds: 2}
          lifecycle: {preStop: {exec: {command: [sleep, "3"]}}}
          resources: {limits: {memory: 64Mi, cpu: 200m}, requests: {memory: 32Mi, cpu: 50m}}
          volumeMounts: [{name: page, mountPath: /usr/share/nginx/html}]
      volumes: [{name: page, configMap: {name: page}}]
---
apiVersion: v1
kind: Pod
metadata: {name: tool, labels: {app: tool}}
spec:
  runtimeClassName: $1
  terminationGracePeriodSeconds: 1
  initContainers:
    - {name: first, image: alpine, command: [sh, -c, "echo from-init >/shared/first; echo kept >/disk/file"], volumeMounts: [{name: shared, mountPath: /shared}, {name: disk, mountPath: /disk}]}
  containers:
    - name: main
      image: alpine
      command: [sh, -c, "echo main started; exec sleep 3600"]
      env: [{name: NODE_IP, valueFrom: {fieldRef: {fieldPath: status.hostIP}}}, {name: WORD, valueFrom: {secretKeyRef: {name: key, key: word}}}]
      resources: {limits: {memory: 48Mi}}
      volumeMounts: [{name: shared, mountPath: /shared}, {name: disk, mountPath: /disk}, {name: key, mountPath: /key, readOnly: true}, {name: fast, mountPath: /fast}]
    - name: strict
      image: alpine
      command: [sleep, "3600"]
      securityContext: {runAsUser: 1234, runAsGroup: 2345, readOnlyRootFilesystem: true, allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}, seccompProfile: {type: RuntimeDefault}}
      volumeMounts: [{name: shared, mountPath: /shared}]
  volumes:
    - {name: shared, emptyDir: {}}
    - {name: fast, emptyDir: {medium: Memory, sizeLimit: 8Mi}}
    - {name: key, secret: {secretName: key, defaultMode: 0400}}
    - {name: disk, persistentVolumeClaim: {claimName: disk}}
  securityContext: {fsGroup: 3456}
---
apiVersion: batch/v1
kind: Job
metadata: {name: sums}
spec:
  completions: 4
  parallelism: 2
  template: {spec: {runtimeClassName: $1, restartPolicy: Never, containers: [{name: sum, image: alpine, command: [sh, -c, "echo \$((6 * 7))"]}]}}
---
apiVersion: batch/v1
kind: Job
metadata: {name: fails}
spec: {backoffLimit: 0, template: {spec: {runtimeClassName: $1, restartPolicy: Never, containers: [{name: f, image: alpine, command: [sh, -c, "echo bad >/dev/termination-log; exit 7"]}]}}}
---
apiVersion: v1
kind: Pod
metadata: {name: ill}
spec: {runtimeClassName: $1, terminationGracePeriodSeconds: 1, containers: [{name: i, image: alpine, command: [sleep, "3600"], livenessProbe: {exec: {command: ["false"]}, periodSeconds: 1, failureThreshold: 1}}]}
---
apiVersion: v1
kind: Pod
metadata: {name: nosuch}
spec: {runtimeClassName: $1, restartPolicy: Never, containers: [{name: missing, image: alpine, command: [no-such-program]}]}
---
apiVersion: v1
kind: Pod
metadata: {name: wide}
spec: {runtimeClassName: $1, hostNetwork: true, hostPID: true, restartPolicy: Never, containers: [{name: w, image: alpine, command: [sh, -c, "[ \$(cat /proc/1/comm) != sh ] && ls /sys/class/net | grep -c cni0; ls /dev | wc -l | awk '{print (\$1 > 30)}'"], securityContext: {privileged: true}}]}
Y
}

# try NAME COMMAND...: a line that says what came out.
say() { echo "$1|$(shift; "$@" 2>&1 | tr '\n' ' ' | sed 's/ *$//')"; }
wait_for() { local want=$1; shift; for _ in $(seq 60); do [ "$("$@" 2>/dev/null)" = "$want" ] && break; sleep 1; done; "$@"; }
# The word for why it ended comes from containerd, which sometimes hears too late that it was the memory, with runc
# too. So there are up to four tries.
greedy() { # RUNTIME CLASS
  local said
  for try in 1 2 3 4; do
    k -n "with-$1" apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: {name: greedy-$try}
spec: {runtimeClassName: $2, restartPolicy: Never, containers: [{name: g, image: alpine, command: [sh, -c, "tail /dev/zero"], resources: {limits: {memory: 32Mi}}}]}
Y
    k -n "with-$1" wait --for=jsonpath='{.status.phase}'=Failed "pod/greedy-$try" --timeout 60s >/dev/null
    said=$(k -n "with-$1" get pod "greedy-$try" -o jsonpath='{.status.containerStatuses[0].state.terminated.reason} {.status.containerStatuses[0].state.terminated.exitCode}')
    [ "$said" = "OOMKilled 137" ] && break
  done
  echo "$said"
}
run() { # RUNTIME
  n() { k -n "with-$1" "${@:2}"; }
  local r=$1 class=$1; k create namespace "with-$r" >/dev/null
  [ "$r" = runc ] && class=runc
  things $class | n $r apply -f - >/dev/null
  say "a deployment gets ready" sh -c "$K3S kubectl -n with-$r rollout status deployment/web --timeout 100s | tail -1"
  n $r wait --for=condition=Ready pod/tool --timeout 100s >/dev/null
  say "it runs with the runtime that was asked for" n $r get pod tool -o jsonpath='{.spec.runtimeClassName}'
  say "a service by its name" n $r exec tool -c main -- wget -T 5 -qO- http://web/
  say "and by its full name" n $r exec tool -c main -- wget -T 5 -qO- "http://web.with-$r.svc.cluster.local/"
  local ip; ip=$(n $r get service web -o jsonpath='{.spec.clusterIP}')
  say "from the node" curl -s --noproxy "$ip" -m 5 "http://$ip/"
  say "logs" n $r logs tool -c main
  say "init container and shared directory" n $r exec tool -c strict -- cat /shared/first
  say "a claimed volume" n $r exec tool -c main -- cat /disk/file
  say "secret as file and variable" n $r exec tool -c main -- sh -c 'cat /key/word; echo " $WORD $(stat -Lc %a /key/word)"; test -n "$NODE_IP"'
  say "a directory in memory" n $r exec tool -c main -- sh -c 'grep " /fast " /proc/mounts | cut -d" " -f3'
  say "input, output and exit code of exec" sh -c "echo typed | timeout 60 $K3S kubectl -n with-$r exec -i tool -c main -- sh -c 'cat; echo said >&2; exit 5' 2>$BOX/$r.err; echo \$?; cat $BOX/$r.err"
  say "a terminal" sh -c "timeout 60 script -qec '$K3S kubectl -n with-$r exec -it tool -c main -- tty' /dev/null </dev/null | grep -o '/dev/pts/[0-9]*'"
  say "user, groups and rights" n $r exec tool -c strict -- sh -c 'id; grep -E "CapEff|NoNewPrivs|Seccomp:" /proc/self/status; touch /x 2>&1'
  say "memory limit" n $r exec tool -c main -- sh -c 'cat /sys/fs/cgroup/memory/memory.limit_in_bytes /sys/fs/cgroup/memory.max 2>/dev/null'
  say "processor limit" n $r exec deployment/web -- sh -c 'cat /sys/fs/cgroup/cpu/cpu.cfs_quota_us /sys/fs/cgroup/cpu.max 2>/dev/null'
  say "no processes of other containers" n $r exec tool -c strict -- sh -c 'ls -d /proc/[0-9]* | wc -l | awk "{print (\$1 < 6)}"'
  say "copy a file in" sh -c "echo copied >$BOX/$r.txt; $K3S kubectl -n with-$r cp $BOX/$r.txt tool:/shared/c -c main && $K3S kubectl -n with-$r exec tool -c strict -- cat /shared/c"
  say "forward a port" sh -c "$K3S kubectl -n with-$r port-forward service/web $2:80 >/dev/null 2>&1 & P=\$!; sleep 2; curl -s --noproxy 127.0.0.1 -m 5 http://127.0.0.1:$2/; kill \$P"
  say "a container added for debugging" sh -c "timeout 60 $K3S kubectl -n with-$r debug tool --image=alpine --target=main -c look -- sh -c 'ps | grep -c [s]leep' >/dev/null 2>&1; for i in 1 2 3 4 5 6 7 8 9; do $K3S kubectl -n with-$r logs tool -c look 2>/dev/null | grep . && break; sleep 1; done"
  say "a job" sh -c "$K3S kubectl -n with-$r wait --for=condition=Complete job/sums --timeout 60s; $K3S kubectl -n with-$r logs -l job-name=sums"
  say "a job that fails" wait_for "7 bad" n $r get pods -l job-name=fails -o jsonpath='{.items[0].status.containerStatuses[0].state.terminated.exitCode} {.items[0].status.containerStatuses[0].state.terminated.message}'
  say "too much memory" greedy $r $class
  say "a program that is not there" wait_for "StartError 128" n $r get pod nosuch -o jsonpath='{.status.containerStatuses[0].state.terminated.reason} {.status.containerStatuses[0].state.terminated.exitCode}'
  say "host namespaces and all devices" sh -c "$K3S kubectl -n with-$r wait --for=jsonpath={.status.phase}=Succeeded pod/wide --timeout 30s >/dev/null; $K3S kubectl -n with-$r logs wide"
  say "a failed probe starts it again" sh -c "for i in \$(seq 40); do [ \$($K3S kubectl -n with-$r get pod ill -o jsonpath='{.status.containerStatuses[0].restartCount}') -gt 0 ] && echo yes && break; sleep 1; done"
  # Someone asks all the time while a new version comes up.
  n $r exec tool -c main -- sh -c 'for i in $(seq 150); do wget -T 2 -qO /dev/null http://web/ || echo lost; sleep 0.1; done; echo asked' >"$BOX/$r.asked" 2>&1 & local asks=$!
  n $r set env deployment/web VERSION=two >/dev/null
  say "a rolling update" sh -c "$K3S kubectl -n with-$r rollout status deployment/web --timeout 100s | tail -1"
  say "to the new version" n $r exec deployment/web -- sh -c 'echo $VERSION'
  wait $asks; say "without a lost answer" sh -c "grep -c lost $BOX/$r.asked; tail -1 $BOX/$r.asked"
  n $r rollout undo deployment/web >/dev/null 2>&1; n $r rollout status deployment/web --timeout 100s >/dev/null
  say "and back" n $r exec deployment/web -- sh -c 'echo $VERSION'
  say "fewer" sh -c "$K3S kubectl -n with-$r scale deployment/web --replicas 1 >/dev/null; for i in \$(seq 30); do [ \$($K3S kubectl -n with-$r get pods -l app=web --no-headers | wc -l) = 1 ] && echo one && break; sleep 1; done"
}
k apply -f - >/dev/null <<'Y'
{apiVersion: node.k8s.io/v1, kind: RuntimeClass, metadata: {name: runc}, handler: runc}
Y
run runc 18201 >"$BOX/runc" & one=$!; run bloodman 18202 >"$BOX/bloodman"; wait $one
sed -i 's/with-runc/with-it/g; s/^it runs with.*|runc$/it runs with the runtime that was asked for|itself/' "$BOX/runc"
sed -i 's/with-bloodman/with-it/g; s/^it runs with.*|bloodman$/it runs with the runtime that was asked for|itself/' "$BOX/bloodman"
while IFS='|' read -r name what; do
  all=$((all + 1)); other=$(grep -F "$name|" "$BOX/runc" | head -1 | cut -d'|' -f2-)
  # The same error twice proves nothing.
  if [ "$what" = "$other" ] && [ -n "$what" ] && [[ "$what" != *"rror from server"* ]] && [[ "$what" != *"timed out"* ]]; then pass=$((pass + 1)); echo "ok    $name: ${what:0:110}"; else echo "FAIL  $name"; echo "  runc:     $other"; echo "  bloodman: $what"; fi
done <"$BOX/bloodman"
echo; echo "$pass of $all the same as with runc"
[ "$pass" = "$all" ] && [ "$all" -gt 30 ]
