#!/bin/bash
# Starts containers from YAML and JSON files, and checks what is printed as YAML.
# usage: e2e/files.sh out/bloodman    (as root, with access to Docker Hub and python3 with PyYAML)
# With KERNEL=<vmlinuz>, a sandbox too.
V=$(realpath "$1")
BOX=$(mktemp -d /tmp/bloodman-files.XXXX); export BLOODMAN_DATA=$BOX/data
# A user gets limits, and can pause, only with cgroup v2 and a systemd of their own.
LIMITS=yes; [ "$(id -u)" = 0 ] || [ -e /sys/fs/cgroup/cgroup.controllers -a -e "/run/user/$(id -u)/bus" ] || LIMITS=
pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  $3"; fi
}
# What another reader of YAML makes of the input.
read_yaml() { python3 -I -c "import sys, yaml; d = list(yaml.safe_load_all(sys.stdin)); print($1)"; }
python3 -I -c 'import yaml' || exit 2
"$V" pull alpine >/dev/null 2>&1 || { echo "cannot pull alpine"; exit 1; }
mkdir "$BOX/site"; echo from-the-file >"$BOX/site/index"; echo 'FROM_FILE=f' >"$BOX/vars"
cat >"$BOX/web.yaml" <<'Y'
x-common: &common
  A: one
image: alpine:${TAG:-latest}
container_name: web
command: sh -c 'echo started; while true; do printf "HTTP/1.0 200 OK\r\n\r\nby yaml" | nc -l -p 80; done'
environment:
  <<: *common
  B: "${B_HERE-none}"
  PRICE: $$5
env_file: vars
ports: ["127.0.0.1:18090:80"]
volumes:
  - ./site:/site:ro
  - {type: tmpfs, target: /scratch}
mem_limit: 64m
working_dir: /site
labels: {team: "no"}
ulimits: {nofile: {soft: 100, hard: 200}}
deploy: {resources: {limits: {pids: 50}}}
Y
# From another directory, because paths start where the file is.
(cd / && B_HERE=bee "$V" run -d --file "$BOX/web.yaml" >/dev/null) || exit 1
sleep 0.5
check "port" "by yaml" "$(curl -s --noproxy 127.0.0.1 -m 5 http://127.0.0.1:18090/)"
check "variables" "one bee \$5 f" "$("$V" exec web sh -c 'echo $A $B $PRICE $FROM_FILE')"
check "directory and volume" "/site from-the-file" "$("$V" exec web sh -c 'echo $PWD $(cat index)')"
check "read-only volume" "Read-only file system" "$("$V" exec web touch /site/x 2>&1 | sed 's/.*: //')"
[ -z "$LIMITS" ] || check "limits" "67108864 50 100" "$("$V" exec web sh -c 'echo $(cat /sys/fs/cgroup/memory/memory.limit_in_bytes /sys/fs/cgroup/memory.max 2>/dev/null) $(cat /sys/fs/cgroup/pids/pids.max /sys/fs/cgroup/pids.max 2>/dev/null)') $("$V" inspect web | grep -o 'nofile=[0-9]*' | cut -d= -f2)"
check "ps as YAML" "web running ['team=no'] ['127.0.0.1:18090:80']" "$("$V" ps --yaml | read_yaml "d[0][0]['name'], d[0][0]['status'], d[0][0]['labels'], d[0][0]['ports']")"
check "ps as YAML says the same as JSON" "True" "$("$V" ps --json >"$BOX/ps.json"; "$V" ps --yaml | python3 -I -c 'import json, sys, yaml; print(yaml.safe_load(sys.stdin) == json.load(open(sys.argv[1])))' "$BOX/ps.json")"
check "images as YAML" "docker.io/library/alpine:latest" "$("$V" images --yaml | read_yaml "d[0][0]['name']")"
check "inspect as YAML says the same as JSON" "True" "$("$V" inspect web >"$BOX/web.json"; "$V" inspect --yaml web | python3 -I -c 'import json, sys, yaml; print(yaml.safe_load(sys.stdin) == json.load(open(sys.argv[1])))' "$BOX/web.json")"
check "two at once are two documents" "2" "$("$V" inspect --yaml web alpine | read_yaml "len(d)")"
"$V" rm -f web >/dev/null
check "nothing is an empty list" "[]" "$("$V" ps --yaml | read_yaml "d[0]")"

echo '{"image": "alpine", "entrypoint": ["echo", "from"], "command": ["json"], "network_mode": "none"}' >"$BOX/a.json"
check "JSON" "from json" "$("$V" run --rm --file "$BOX/a.json")"
check "own command" "from here" "$("$V" run --rm --file "$BOX/a.json" here)"
check "own options" "x" "$("$V" run --rm --file "$BOX/a.json" --entrypoint printf x)"
check "from the input" "from json" "$("$V" run --rm --file - <"$BOX/a.json")"
refused() { "$V" run --rm --file - 2>&1 >/dev/null | head -1; }
check "unknown setting" "bloodman: the file has a setting \"memory\" that Bloodman does not know" "$(echo '{image: alpine, memory: 1g}' | refused)"
check "missing variable" "bloodman: the variable NOT_HERE is missing: set it" "$(echo 'image: alpine:${NOT_HERE:?set it}' | refused)"
check "where a mistake is" "line 2" "$(printf 'image: alpine\nimage: other\n' | refused | grep -o 'line [0-9]*')"
check "a sandbox never becomes a container" 125 "$(echo '{image: alpine, x-bloodman: {workspace: none}}' | "$V" run --rm --file - true >/dev/null 2>&1; echo $?)"

if [ -n "$KERNEL" ]; then
  cat >"$BOX/agent.yaml" <<Y
image: alpine
container_name: agent
environment: {WHO: agent}
mem_limit: 512m
x-bloodman: {workspace: ./site, allow: [example.com], kernel: "$KERNEL"}
Y
  (cd / && "$V" sandbox run -d --file "$BOX/agent.yaml" >/dev/null) || exit 1
  check "a sandbox from a file" "agent from-the-file" "$("$V" exec agent sh -c 'echo $WHO $(cat index)')"
  check "what it may reach" "example.com" "$("$V" inspect --yaml agent | read_yaml "d[0]['wishes']['sandbox']['allow'][0]")"
  "$V" exec agent wget -T 5 -qO- http://example.org/ >/dev/null 2>&1
  check "its log as YAML" "deny" "$("$V" sandbox log --yaml agent | read_yaml "d[0][0]['verdict']")"
  "$V" rm -f agent >/dev/null
fi
echo; echo "$pass of $all passed"
[ "$pass" = "$all" ]
