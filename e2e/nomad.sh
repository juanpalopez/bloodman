#!/bin/bash
# Starts HashiCorp Nomad with Docker, runs the same jobs with runc and with Bloodman, and compares what comes out.
# usage: e2e/nomad.sh out/bloodman NOMAD    (as root, with Docker's own programs and access to Docker Hub; NOMAD is its program)
set -u
BOX=$(mktemp -d /tmp/bloodman-nomad.XXXX); NOMAD=$(realpath "$2"); all=0; pass=0
ln -s "$(realpath "$1")" "$BOX/bloodman-runc"
dockerd --data-root "$BOX/docker" --exec-root "$BOX/exec" -H "unix://$BOX/s" -p "$BOX/pid" --bip 172.31.78.1/24 \
  --add-runtime "bloodman=$BOX/bloodman-runc" >"$BOX/docker.log" 2>&1 & DOCKER=$!
cat >"$BOX/agent.hcl" <<T
disable_update_check = true
data_dir = "$BOX/nomad"
bind_addr = "127.0.0.1"
advertise {
  http = "127.0.0.1"
  rpc = "127.0.0.1"
  serf = "127.0.0.1"
}
server {
  enabled = true
  bootstrap_expect = 1
}
client {
  enabled = true
  servers = ["127.0.0.1"]
  network_interface = "lo"
  # A test has no business asking a cloud which machine this is.
  options = { "driver.allowlist" = "docker", "fingerprint.denylist" = "env_aws,env_gce,env_azure,env_digitalocean,consul,vault" }
}
plugin "docker" {
  config {
    endpoint = "unix://$BOX/s"
    allow_runtimes = ["runc", "bloodman"]
    volumes { enabled = true }
  }
}
T
d() { docker -H "unix://$BOX/s" "$@"; }
for _ in $(seq 100); do d info >/dev/null 2>&1 && break; sleep 0.2; done
d pull -q alpine >/dev/null && d pull -q nginx:alpine >/dev/null || { echo "cannot pull the images"; exit 2; }
"$NOMAD" agent -config "$BOX/agent.hcl" >"$BOX/log" 2>&1 & AGENT=$!
end() {
  for j in $("$NOMAD" job status 2>/dev/null | awk 'NR > 1 {print $1}'); do timeout 30 "$NOMAD" job stop -purge "$j" >/dev/null 2>&1; done
  kill $AGENT; wait $AGENT 2>/dev/null; kill $DOCKER; wait $DOCKER 2>/dev/null; echo "logs are in $BOX"
}
trap end EXIT
export NOMAD_CLI_SHOW_HINTS=false NOMAD_ADDR=http://127.0.0.1:4646 NO_PROXY="${NO_PROXY:-localhost},127.0.0.1"
nom() { timeout 100 "$NOMAD" "$@"; }
for _ in $(seq 60); do nom node status 2>/dev/null | grep -q ready && nom node status -self -json 2>/dev/null | grep -q '"driver.docker": "1"' && break; sleep 1; kill -0 $AGENT 2>/dev/null || break; done
nom node status -self -json | grep -q '"driver.docker": "1"' || { tail -20 "$BOX/log"; echo "Nomad did not start with Docker"; exit 1; }

# A job that Nomad does not take is a fault of this file.
go() { nom job run -detach "$1" >/dev/null || { echo "Nomad did not take $1" >&2; kill $$; exit 1; }; }
web() { # RUNTIME VERSION
  cat <<T
job "web-$1" {
  update {
    max_parallel = 1
    min_healthy_time = "1s"
    healthy_deadline = "40s"
    progress_deadline = "60s"
  }
  group "web" {
    count = 2
    network {
      port "http" { to = 80 }
    }
    service {
      name = "web-$1"
      provider = "nomad"
      port = "http"
      check {
        type = "http"
        path = "/"
        interval = "1s"
        timeout = "1s"
      }
    }
    task "web" {
      driver = "docker"
      config {
        image = "nginx:alpine"
        runtime = "$1"
        ports = ["http"]
        volumes = ["local/page:/usr/share/nginx/html:ro"]
      }
      template {
        destination = "local/page/index.html"
        change_mode = "noop"
        data = "version $2 {{ env \"NOMAD_ALLOC_INDEX\" | len }}"
      }
      env { WORD = "hello" }
      resources {
        cpu = 100
        memory = 48
      }
    }
  }
}
T
}
batch() { # RUNTIME NAME COMMAND EXTRA: one that runs once
  cat <<T
job "$2-$1" {
  type = "batch"
  group "g" {
    reschedule {
      attempts = 0
      unlimited = false
    }
    restart {
      attempts = ${5:-0}
      interval = "10m"
      delay = "1s"
      mode = "fail"
    }
    task "t" {
      driver = "docker"
      config {
        image = "alpine"
        runtime = "$1"
        command = "sh"
        args = ["-c", "$3"]
        $4
      }
      resources {
        cpu = 50
        memory = 32
      }
    }
  }
}
T
}
alloc() { nom job allocs -json "$1" | python3 -Ic 'import json,sys; print(next(a["ID"] for a in sorted(json.load(sys.stdin), key=lambda a: -a["CreateIndex"]) if a["DesiredStatus"] == "run"))'; }
# how JOB: how its last run ended, after waiting for that.
how() {
  for _ in $(seq 40); do
    nom job allocs -json "$1" | python3 -Ic '
import json, sys
all = sorted(json.load(sys.stdin), key=lambda a: -a["CreateIndex"])
if not all: sys.exit(1)  # Nomad has not placed it yet.
a = all[0]
t = list((a["TaskStates"] or {"": {"State": "", "Events": []}}).values())[0]
if t["State"] != "dead": sys.exit(1)
ends = [e["Details"] for e in t["Events"] if e["Type"] == "Terminated"]
print(a["ClientStatus"], "restarts", t["Restarts"], "exit", [e.get("exit_code") for e in ends], "out of memory", [e.get("oom_killed") for e in ends])' && return
    sleep 1
  done; echo "did not end"
}
say() { echo "$1|$(shift; "$@" 2>&1 | tr '\n' ' ' | sed 's/ *$//')"; }
ask() { # RUNTIME: what each copy of the service answers, found by its name as a client would
  nom service info -json "web-$1" | python3 -Ic '
import json, sys, urllib.request
get = urllib.request.build_opener(urllib.request.ProxyHandler({})).open
for s in json.load(sys.stdin): print(get("http://%s:%d/" % (s["Address"], s["Port"]), timeout=5).read().decode().strip())'
}
# Docker sometimes hears too late that it was the memory that ended a container, with runc as often as with Bloodman.
# So there are up to four tries.
greedy() { # RUNTIME
  local said
  for try in 1 2 3 4; do
    batch "$1" "greedy$try" 'tail /dev/zero' "" >"$BOX/$1.g"; go "$BOX/$1.g" >/dev/null
    said=$(how "greedy$try-$1"); [[ "$said" == *"'true'"* ]] && break
  done
  echo "$said"
}
run() { # RUNTIME
  local r=$1 a
  web $r one >"$BOX/$r.nomad"; go "$BOX/$r.nomad"
  deployed() { for _ in $(seq 60); do nom job deployments -latest -json "web-$r" 2>/dev/null | python3 -Ic 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d, list) else d; print(d["Status"]); sys.exit(d["Status"] not in ("successful", "failed"))' >"$BOX/$r.state" && break; sleep 1; done; cat "$BOX/$r.state"; }
  say "a service gets healthy" deployed
  a=$(alloc "web-$r")
  say "Docker ran it with what was asked for" sh -c "docker -H unix://$BOX/s ps -q --filter name=$a | xargs docker -H unix://$BOX/s inspect -f '{{.HostConfig.Runtime}}' | sed 's/^$r\$/itself/'"
  say "its answers" ask $r
  say "exec" nom alloc exec -i=false -t=false -task web "$a" sh -c 'echo $WORD; id -u; exit 3'
  say "the exit code of exec" sh -c "'$NOMAD' alloc exec -i=false -t=false -task web $a sh -c 'exit 3' >/dev/null 2>&1; echo \$?"
  say "input of exec" sh -c "echo typed | timeout 20 '$NOMAD' alloc exec -i -t=false -task web $a cat"
  say "memory limit" nom alloc exec -i=false -t=false -task web "$a" sh -c 'cat /sys/fs/cgroup/memory/memory.limit_in_bytes 2>/dev/null || cat /sys/fs/cgroup/memory.max'
  say "processor share" nom alloc exec -i=false -t=false -task web "$a" sh -c 'cat /sys/fs/cgroup/cpu/cpu.shares 2>/dev/null || cat /sys/fs/cgroup/cpu.weight'
  say "its directories" nom alloc exec -i=false -t=false -task web "$a" sh -c 'ls -d /alloc /local /secrets; echo x >/alloc/data/x && cat /alloc/data/x'
  # Asked of Docker, because Nomad 2.1.1 showed no numbers here, with runc neither.
  say "memory in use, between 1 and 48 MB" sh -c "curl -s --unix-socket $BOX/s \"http://docker/containers/web-$a/stats?stream=false\" | python3 -Ic 'import json, sys; u = json.load(sys.stdin)[\"memory_stats\"][\"usage\"]; print(\"yes\" if 1e6 < u < 5e7 else u)'"
  say "restart" sh -c "'$NOMAD' alloc restart $a >/dev/null; for i in \$(seq 40); do '$NOMAD' alloc exec -i=false -t=false -task web $a echo back 2>/dev/null && break; sleep 1; done"
  say "a signal" sh -c "'$NOMAD' alloc signal -s SIGHUP $a && sleep 1 && '$NOMAD' alloc logs -stderr $a web | grep -c 'signal 1 (SIGHUP)'"
  web $r two >"$BOX/$r.nomad"; go "$BOX/$r.nomad"; sleep 2
  say "an update, one after the other" deployed
  say "answers of the new version" ask $r
  nom job revert -detach "web-$r" 0 >/dev/null; sleep 2; say "back to the version before" deployed; say "and its answers" ask $r
  batch $r sum 'echo $((6 * 7)); echo said >&2' "" >"$BOX/$r.b"; go "$BOX/$r.b"
  say "a batch job" how "sum-$r"; a=$(alloc "sum-$r"); say "its output" sh -c "'$NOMAD' alloc logs $a; '$NOMAD' alloc logs -stderr $a"
  batch $r bad 'exit 7' "" 2 >"$BOX/$r.b"; go "$BOX/$r.b"; say "a job that fails and is tried again" how "bad-$r"
  say "too much memory" greedy $r
  batch $r strict 'id; grep -E CapEff /proc/self/status; touch /x 2>&1; sysctl -n net.core.somaxconn; grep -c . /etc/hosts' 'readonly_rootfs = true
        cap_drop = ["all"]
        sysctl = { "net.core.somaxconn" = "777" }
        extra_hosts = ["other:10.1.2.3"]' >"$BOX/$r.b"
  go "$BOX/$r.b"; say "a strict job" how "strict-$r"; a=$(alloc "strict-$r"); say "what it sees" nom alloc logs "$a"
  nom job stop -detach "web-$r" >/dev/null
  say "stopped" sh -c "for i in \$(seq 30); do [ -z \"\$(docker -H unix://$BOX/s ps -q --filter label=com.hashicorp.nomad.alloc_id --filter ancestor=nginx:alpine)\" ] && echo gone && break; sleep 1; done"
}
# One after the other: they would fight for the processor shares and ports of one machine.
run runc >"$BOX/runc"; run bloodman >"$BOX/bloodman"
while IFS='|' read -r name what; do
  all=$((all + 1)); other=$(grep -F "$name|" "$BOX/runc" | head -1 | cut -d'|' -f2-)
  # The same error twice proves nothing.
  if [ "$what" = "$other" ] && [ -n "$what" ] && [[ "$what" != *"rror "* ]] && [[ "$what" != *"did not end"* ]] && [[ "$what" != *Traceback* ]]; then pass=$((pass + 1)); echo "ok    $name: ${what:0:110}"; else echo "FAIL  $name"; echo "  runc:     ${other:0:600}"; echo "  bloodman: ${what:0:600}"; fi
done <"$BOX/bloodman"
echo; echo "$pass of $all the same as with runc"
[ "$pass" = "$all" ] && [ "$all" -gt 20 ]
