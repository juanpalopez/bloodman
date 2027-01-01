#!/bin/bash
# Checks the events, and the health checks that images bring along.
# usage: e2e/events.sh out/bloodman    (as root or as a user, with access to Docker Hub)
V=$(realpath "$1")
export BLOODMAN_DATA=${BLOODMAN_DATA:-$(mktemp -d /tmp/bloodman-events.XXXX)}
# A user gets limits, and can pause, only with cgroup v2 and a systemd of their own.
LIMITS=yes; [ "$(id -u)" = 0 ] || [ -e /sys/fs/cgroup/cgroup.controllers -a -e "/run/user/$(id -u)/bus" ] || LIMITS=
PAUSED=; [ -z "$LIMITS" ] || PAUSED=" pause unpause"
EVENTS=$((5 + $(echo $PAUSED | wc -w)))
pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  $3"; fi
}
IMAGE=axllent/mailpit:v1.27 # Its image says how to check it.
"$V" pull alpine >/dev/null 2>&1 && "$V" pull "$IMAGE" >/dev/null 2>&1 || { echo "cannot pull the images"; exit 1; }
past() { "$V" events --since 10m --until now "$@"; }
# What happened to a container or another thing, one word for each.
story() { echo $(past "$@" | cut -d' ' -f3); }
LOG=$(mktemp /tmp/bloodman-events.XXXX)
"$V" events --filter container=web --json >"$LOG" & reader=$!; sleep 0.2
"$V" run -d --name web --label team=a alpine sleep 60 >/dev/null
[ -z "$LIMITS" ] || { "$V" pause web; "$V" unpause web; } >/dev/null
"$V" kill web >/dev/null; "$V" wait web >/dev/null; "$V" rm web >/dev/null
"$V" run --name other --rm alpine sh -c 'exit 3'
sleep 0.3; kill $reader
check "the life of a container" "create start$PAUSED kill die destroy" "$(story --filter container=web)"
check "told while it happens" "create start$PAUSED kill die destroy" "$(python3 -I -c 'import json, sys; print(*[json.loads(l)["action"] for l in open(sys.argv[1])])' "$LOG")"
check "the exit code" "die (exit=3, image=docker.io/library/alpine:latest, name=other)" "$(past --filter container=other --filter event=die | cut -d' ' -f3,5-)"
check "by label" "$EVENTS" "$(past --filter label=team=a | wc -l)"
check "images" "pull pull" "$(story --filter kind=image)"
"$V" network create n >/dev/null; "$V" volume create v >/dev/null; "$V" volume rm v >/dev/null; "$V" network rm n >/dev/null
check "networks and volumes" "create create destroy destroy" "$(echo $(past --since 2s | grep -E ' (network|volume) ' | cut -d' ' -f3))"
check "nothing from before, unless asked for" "" "$("$V" events --until now)"
check "a wrong filter" "1" "$("$V" events --until now --filter colour=red 2>/dev/null; echo $?)"
for i in 1 2 3 4 5 6 7 8; do "$V" run --rm --network none --name "many$i" alpine true & done; wait
check "many at once" "32" "$(past --json | python3 -I -c 'import json, sys; print(sum(json.loads(l)["name"].startswith("many") for l in sys.stdin))')"

"$V" run -d --name mail --health-interval 200ms "$IMAGE" >/dev/null
for _ in $(seq 50); do [ "$("$V" ps | grep -c ' healthy ')" = 1 ] && break; sleep 0.1; done
check "the image's own health check" "healthy" "$("$V" ps | awk '$NF == "mail" {print $(NF - 2)}' | grep -o healthy || "$V" ps)"
check "and its event" "health (health=healthy" "$(past --filter container=mail --filter event=health | cut -d' ' -f3,5 | tr -d ,)"
"$V" rm -f mail >/dev/null
"$V" run -d --name mail --no-healthcheck "$IMAGE" >/dev/null
check "unless it is not wanted" "" "$("$V" ps --json | grep -o '"health":"[a-z]*"')"
"$V" rm -f mail >/dev/null
# A file that has grown too large makes room for a new one, and the old one is still read.
python3 -I -c 'import sys; open(sys.argv[1], "a").write(("x" * 99 + "\n") * 45000)' "$BLOODMAN_DATA/events"
"$V" run --rm --network none --name late alpine true
check "a new file when it is full" "create start die destroy $EVENTS" "$(story --filter container=late) $(past --filter container=web | wc -l)"
echo; echo "$pass of $all passed"
[ "$pass" = "$all" ]
