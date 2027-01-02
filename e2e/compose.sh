#!/bin/bash
# Runs a Compose project from its first start to its end.
# usage: e2e/compose.sh out/bloodman    (as root or as a user, with access to Docker Hub)
# It leaves its files in /tmp/bloodman-compose.*
V=$(realpath "$1")
BOX=$(mktemp -d /tmp/bloodman-compose.XXXX); export BLOODMAN_DATA=$BOX/data
pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  $3"; fi
}
"$V" pull alpine >/dev/null 2>&1 || { echo "cannot pull alpine"; exit 1; }
mkdir -p "$BOX/shop/sub" "$BOX/shop/parts"; cd "$BOX/shop" || exit 1
echo 'TAG=latest' >.env; echo 'WORD="from a file"' >words.env; echo 'secret-word' >key.txt
cat >parts/base.yaml <<'Y'
services:
  server:
    image: alpine:${TAG}
    stop_grace_period: 1s
    volumes: ["../page:/page:ro"]
    command: sh -c 'while true; do printf "HTTP/1.0 200 OK\r\n\r\n$$NAME $$(cat /page/*)" | nc -l -p 80; done'
Y
cat >compose.yaml <<'Y'
services:
  web:
    extends: {file: parts/base.yaml, service: server}
    environment: [NAME=web]
    env_file: words.env
    ports: ["127.0.0.1:18095:80", {target: 53, published: 18095, host_ip: 127.0.0.1, protocol: udp}]
    depends_on:
      db: {condition: service_healthy}
      setup: {condition: service_completed_successfully}
    secrets: [key]
    networks: {default: {aliases: [front]}, inner: }
  db:
    image: alpine
    command: sh -c 'sleep 0.5; touch /data/ready; echo db is up; exec sleep 600'
    init: true
    stop_grace_period: 1s
    volumes: [data:/data, /scratch]
    healthcheck: {test: [CMD, test, -e, /data/ready], interval: 100ms, retries: 50}
    networks: [inner]
  setup:
    image: alpine
    command: [sh, -c, "echo done > /data/setup"]
    volumes: [data:/data]
  tool:
    image: alpine
    profiles: [extra]
    entrypoint: [echo, tool]
    command: says
networks:
  inner:
volumes:
  data:
secrets:
  key: {file: ./key.txt}
Y
C() { "$V" compose "$@"; }
check "version" "$("$V" --version | awk '{print $NF}')" "$(C version --short)"
ask() { curl -s --noproxy 127.0.0.1 -m 5 http://127.0.0.1:18095/; }
ids() { C ps -q "$@"; }
check "config needs no start" "db setup web" "$(echo $(C config --services | sort))"
C up -d 2>"$BOX/up" || { cat "$BOX/up"; exit 1; }
# The directory for a volume was made, because it was missing.
echo hello >page/index
check "the order" "db setup web" "$(echo $(sed -n 's/^shop-\(.*\)-1: started/\1/p' "$BOX/up"))"
sleep 0.3; ask >/dev/null; sleep 0.1  # The first answer was ready before the page was.
check "web answers" "web hello" "$(ask)"
check "where its ports are" "127.0.0.1:18095 127.0.0.1:18095 1" "$(C port web 80) $(C port web 53/udp) $(C port web 53 >/dev/null 2>&1; echo $?)"
check "names between services" "web hello" "$(C exec db wget -T 3 -qO- http://web/)"
check "another name, in one network only" "1" "$(C exec db wget -T 3 -qO- http://front/ >/dev/null 2>&1; echo $?)"
check "a file of variables, and a secret" "from a file secret-word" "$(C exec web sh -c 'echo $WORD $(cat /run/secrets/key)')"
check "ps" "db healthy web running" "$(echo $(C ps | awk 'NR > 1 {print $2, $4}'))"
check "ps with those that ended" "db setup web" "$(echo $(C ps -a | awk 'NR > 1 {print $2}' | sort))"
check "logs" "db-1 | db is up" "$(C logs db)"
check "from a directory below" "$(ids)" "$(cd sub && ids)"
before=$(ids)
C up -d 2>/dev/null; check "up again changes nothing" "$before" "$(ids)"
db=$(ids db); "$V" exec "$db" sh -c 'echo kept >/scratch/x'
cat >compose.override.yaml <<'Y'
services:
  db: {environment: {NEW: "1"}}
Y
C up -d 2>"$BOX/up"
check "a change makes only that one anew" "yes same" "$([ "$(ids db)" != "$db" ] && echo yes) $([ "$(ids web)" = "$(echo "$before" | tail -1)" ] && echo same)"
check "its volumes stay" "1 kept done" "$(C exec db sh -c 'echo $NEW $(cat /scratch/x) $(cat /data/setup)')"
C up -d --scale setup=2 2>/dev/null
check "scale" "shop-setup-1 shop-setup-2" "$(echo $(C ps -a setup | awk 'NR > 1 {print $1}'))"
check "run once" "hello from run 3" "$(echo $(C run --rm --no-deps web sh -c 'echo hello from run; exit 3' 2>/dev/null; echo $?))"
check "run is over" "0" "$("$V" ps -a | grep -c -- '-run-')"
check "a profile" "tool says|tool sings" "$(C run --rm tool 2>/dev/null)|$(C run --rm tool sings 2>/dev/null)"
C stop 2>/dev/null; stopped=$(ids | wc -l); C start 2>/dev/null; sleep 0.3
check "stop and start" "0 web hello" "$stopped $(ask)"
check "project by name alone" "db web" "$(cd / && echo $("$V" compose -p shop ps | awk 'NR > 1 {print $2}' | sort))"
check "ls" "shop 2 of 4" "$(C ls | awk 'NR > 1 {print $1, $2, $3, $4}')"
python3 -I - <<'P'
text = open("compose.yaml").read()
start, end = text.index("  setup:\n    image"), text.index("  tool:\n")
text = (text[:start] + text[end:]).replace("      setup: {condition: service_completed_successfully}\n", "")
open("compose.yaml", "w").write(text)
P
check "a service that is gone is told" "1" "$(C up -d 2>&1 | grep -c 'not in the file any more')"
C up -d --remove-orphans 2>/dev/null
check "and removed when asked" "shop-db-1 shop-web-1" "$(echo $(C ps -a | awk 'NR > 1 {print $1}' | sort))"
C down 2>/dev/null
check "down" "0 0 shop_data" "$(ls "$BLOODMAN_DATA/containers" | wc -l) $("$V" network ls -q | wc -l) $("$V" volume ls -q | grep shop)"
C down -v 2>/dev/null; check "down with volumes" "" "$("$V" volume ls -q | grep shop)"

# One that stays in front.
mkdir ../front; cd ../front || exit 1
cat >docker-compose.yml <<'Y'
services:
  one: {image: alpine, command: "sh -c 'echo first; sleep 0.3; printf last; exit 4'"}
  two: {image: alpine, command: "sh -c 'echo here; sleep 60'", init: true}
Y
C up --abort-on-container-exit >"$BOX/out" 2>/dev/null; code=$?
check "up in front, until the first ends" "4|one-1 | first|one-1 | last|two-1 | here" "$code|$(sort "$BOX/out" | paste -sd'|')"
# A shell lets programs in the background ignore Ctrl-C, so Python starts this one.
python3 -I - "$V" "$BOX/out" <<'P'
import signal, subprocess, sys, time
p = subprocess.Popen([sys.argv[1], "compose", "up"], stdout=open(sys.argv[2], "w"), stderr=subprocess.DEVNULL)
time.sleep(1); p.send_signal(signal.SIGINT); p.wait(20)
P
check "ending it ends the containers" "0 1" "$(ids | wc -l) $(grep -c here "$BOX/out")"
C down 2>/dev/null
cat >bad.yaml <<'Y'
services:
  a: {image: alpine, command: "false"}
  b: {image: alpine, command: "true", depends_on: {a: {condition: service_completed_successfully}}}
Y
C -f bad.yaml up -d >/dev/null 2>"$BOX/why"; code=$?
check "one that fails stops those that need it" "1 1" "$code $(grep -c 'depends on a: front-a-1 ended with code 1' "$BOX/why")"
C -f bad.yaml down 2>/dev/null

# Two projects that name the same volume and network.
mkdir ../near; cd ../near || exit 1
cat >compose.yaml <<'Y'
services: {a: {image: alpine, volumes: ["v:/v"]}}
volumes: {v: {name: common}}
networks: {default: {name: shared}}
Y
C -p near up -d 2>/dev/null; C -p far up -d 2>"$BOX/why"
check "what belongs to another project is told" "2" "$(grep -c 'was not made for the project far' "$BOX/why")"
C -p near down 2>/dev/null; C -p far down -v 2>/dev/null
check "and stays" "common" "$("$V" volume ls -q | grep common)"
C -p near down -v 2>/dev/null; check "its own goes" "0" "$("$V" volume ls -q | grep -c common)"
check "labels that only Compose sets" "1" "$(echo 'services: {a: {image: alpine, labels: {com.docker.compose.project: x}}}' | C -f - config 2>&1 | grep -c 'only Compose itself sets')"
echo 'services: {a: {image: "x\e[31m"}, b: {image: alpine, "q\e[31m": 1}}' >odd.yaml
check "no signs that change the terminal" "0" "$(C -f odd.yaml config --images 2>&1 | grep -c $'\033')"
"$V" network rm shared >/dev/null 2>&1

# One whose images are built.
mkdir -p ../made/app; cd ../made || exit 1
echo one >app/word; echo hush >key.txt
cat >app/Dockerfile <<'Y'
FROM alpine
ARG WHO=nobody
COPY word /word
RUN --mount=type=secret,id=key echo "$WHO $(cat /run/secrets/key)" >/who
CMD ["sh", "-c", "cat /word /who; exec sleep 600"]
Y
cat >compose.yaml <<'Y'
services:
  app:
    build: {context: app, args: {WHO: file}, secrets: [key]}
    stop_grace_period: 0s
  inline:
    image: made/inline:1
    build:
      dockerfile_inline: |
        FROM alpine
        COPY app/word /again
    command: cat /again
secrets:
  key: {file: ./key.txt}
Y
said() { C logs --no-log-prefix "$1" | paste -sd' '; }
check "not built and not to be" "1 1" "$(C up -d --no-build app 2>"$BOX/why"; echo $? $(grep -c 'is not built yet' "$BOX/why"))"
C up -d 2>"$BOX/up" || cat "$BOX/up"; sleep 0.3
check "up builds what is missing" "one file hush|one" "$(said app)|$(said inline)"
check "the images" "made-app:latest made/inline:1" "$(echo $("$V" images | awk '/made/ {print $1}' | sed 's/docker.io\///; s/library\///' | sort))"
app=$(ids app); echo two >app/word; C up -d 2>/dev/null
check "up alone does not build again" "$app" "$(ids app)"
C up -d --build 2>/dev/null; sleep 0.3
check "up --build does, and makes the container anew" "two file hush" "$(said app)"
app=$(ids app); C up -d --build 2>/dev/null; check "but not when nothing changed" "$app" "$(ids app)"
check "compose build" "0 line" "$(C build --build-arg WHO=line app >"$BOX/out" 2>/dev/null; echo $? $(C run --rm app cut -d' ' -f1 /who 2>/dev/null))"
echo 'RUN exit 3' >>app/Dockerfile
check "a build that fails" "1 1" "$(C build app >/dev/null 2>"$BOX/why"; echo $? $(grep -c 'the service app could not be built' "$BOX/why"))"
C down --rmi local 2>/dev/null; check "down --rmi local leaves the one with a name" "made/inline:1" "$(echo $("$V" images | awk '/made/ {print $1}' | sed 's/docker.io\///'))"
check "nothing left" "0 0 0 0" "$(ls "$BLOODMAN_DATA/containers" | wc -l) $(grep -c "$BLOODMAN_DATA" /proc/mounts) $(ps -eo args | grep -c '[b]loodman keeper') $(ls /sys/class/net | grep -c '^bloodman-')"
echo; echo "$pass of $all passed"
[ "$pass" = "$all" ]
