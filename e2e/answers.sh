#!/bin/bash
# Reads Bloodman's answers and failures as a program does, and its guide.
# usage: e2e/answers.sh out/bloodman    (as root, or as a user with numbers in /etc/subuid; with access to Docker Hub)
V=$(realpath "$1"); export BLOODMAN_DATA=${BLOODMAN_DATA:-$(mktemp -d /tmp/bloodman-answers.XXXX)}; unset BLOODMAN_JSON
pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  $3"; fi
}
# field PYTHON: what it makes of the last line of the input, which is JSON as d
field() { python3 -Ic 'import json, sys; d = json.loads(sys.stdin.read().strip().split("\n")[-1]); print(eval(sys.argv[1]))' "$1"; }
# failure PYTHON ARGS...: the same for what a call says when it fails
failure() { local what=$1; shift; "$V" --json "$@" 2>&1 >/dev/null </dev/null | field "$what"; }
"$V" pull alpine 2>/dev/null >/dev/null || { echo "cannot pull alpine"; exit 1; }

check "run -d" "('web', 'running', ['sleep', '1000'])" "$("$V" --json run -d --name web alpine sleep 1000 | field '(d["name"], d["status"], d["command"])')"
check "pause" paused "$("$V" --json pause web | field 'd["status"]')"
check "unpause" running "$("$V" --json unpause web | field 'd["status"]')"
check "a list" "[('web', 'running')]" "$("$V" --json ps | field '[(r["name"], r["status"]) for r in d]')"
check "from the environment" "['web']" "$(BLOODMAN_JSON=1 "$V" ps | field '[r["name"] for r in d]')"
check "one that is not there" "('container_not_found', 'stop', 1, ['web'], ['bloodman ps -a'])" "$(failure '(d["error"], d["command"], d["exit_code"], [c["name"] for c in d["state"]["containers"]], d["next"])' stop wbe)"
check "a name that is taken" "('name_taken', 125, 'running')" "$(failure '(d["error"], d["exit_code"], d["state"]["status"])' run --name web alpine true)"
check "one that runs already" already_running "$(failure 'd["error"]' start web)"
check "one that still runs" "('still_running', ['bloodman stop web'])" "$(failure '(d["error"], d["next"])' rm web)"
check "a program that is not there" "('program_not_found', 127)" "$(failure '(d["error"], d["exit_code"])' run --rm alpine nothere)"
check "the same with exec" "('program_not_found', 127)" "$(failure '(d["error"], d["exit_code"])' exec web nothere)"
check "a program's own output and code stay" "{} 4" "$(echo $("$V" --json run --rm alpine sh -c 'echo {}; exit 4' 2>&1; echo $?))"
check "unknown command" "('unknown_command', ['stop'])" "$(failure '(d["error"], d["state"]["similar"])' sotp web)"
check "unknown option" "('unknown_option', ['--name'])" "$(failure '(d["error"], d["state"]["similar"])' run --nmae x alpine)"
check "a wrong value" bad_usage "$(failure 'd["error"]' run -p x:y:z:w alpine)"
check "a wrong file" bad_file "$(echo '{image: alpine, memory: 1g}' | "$V" --json run --file - 2>&1 | field 'd["error"]')"
check "no such image" image_not_found "$(failure 'd["error"]' tag nothere:1 x)"
"$V" run -d --name port -p 18099:80 alpine sleep 1000 >/dev/null
check "a port that is taken" "('port_taken', 'again', ['bloodman rm again'])" "$(failure '(d["error"], d["state"]["name"], d["next"])' run -d --name again -p 18099:80 alpine true)"
check "networks" "created n1 removed" "$(echo $("$V" --json network create n1 | field 'd["status"]') $("$V" --json network ls | field 'd[0]["name"]') $("$V" --json network rm n1 | field 'd["status"]'))"
check "stop" "('exited', 137)" "$("$V" --json stop -t 0 web | field '(d["status"], d["exit_code"])')"
check "wait" 137 "$("$V" --json wait web | field 'd["exit_code"]')"
check "one that does not run" "('not_running', 'exited', 137)" "$(failure '(d["error"], d["state"]["status"], d["state"]["exit_code"])' exec web true)"
check "the same for people" "bloodman: the container web does not run
  now:  web is exited (code 137), from docker.io/library/alpine:latest
  next: bloodman start web
  next: bloodman logs web" "$("$V" exec web true 2>&1)"
check "rm" "removed web" "$("$V" --json rm web | field 'd["status"] + " " + d["name"]')"
check "the plain answers stay" "port" "$("$V" rm -f port)"

# What Docker, containerd and Podman read.
check "runc's failures stay as they are" "bloodman: container does not exist" "$(BLOODMAN_JSON=1 "$V" oci state nothere 2>&1)"
ln -s "$V" "$BLOODMAN_DATA/bloodman-runc"
check "under its other name too" "bloodman: container does not exist" "$(BLOODMAN_JSON=1 "$BLOODMAN_DATA/bloodman-runc" state nothere 2>&1)"

check "guide" 0 "$("$V" guide >/dev/null; echo $?)"
check "a part of a page" "## Exit codes" "$("$V" guide commands exit | head -1)"
check "guide as JSON" "['commands', True]" "$("$V" --json guide commands run | field '[d["topic"], d["text"].startswith("## run and create")]')"
check "every topic" "[]" "$("$V" --json guide list | field '[t["topic"] for t in d if not t["about"] or not t["sections"]]')"
check "unknown topic" "['containers']" "$(failure 'd["state"]["similar"]' guide contaners)"
# What a failure names has to be there.
for c in run stop pull "network ls" "compose up" mcp "sandbox run"; do check "guide for $c" 0 "$($("$V" --json $c --nothere 2>&1 | field 'd["guide"]' | sed "s|^bloodman|$V|") >/dev/null 2>&1; echo $?)"; done

for id in $("$V" ps -a -q); do "$V" rm -f "$id" >/dev/null; done
echo; echo "$pass of $all passed"
[ "$pass" = "$all" ] && rm -rf "$BLOODMAN_DATA"
[ "$pass" = "$all" ]
