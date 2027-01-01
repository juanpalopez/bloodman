#!/bin/bash
# Bloodman on a Mac, from the outside: bash e2e/mac.sh out/bloodman-macos-arm64
# It uses a directory and a Linux machine of its own, and deletes both at the end (KEEP=1 keeps them).
# TEST_DATA=DIR puts them elsewhere; DIR is deleted too.
# PART=containers, PART=build, PART=lifecycle, PART=sandbox or PART=files runs one part.
set -u
B=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
# Not taken from BLOODMAN_DATA, which may be where somebody has their real data.
export BLOODMAN_DATA=${TEST_DATA:-$HOME/.bloodman-test}
mkdir -p "$BLOODMAN_DATA"
# A machine that runs already would go on with the directory that is deleted here.
"$B" machine stop
T=$(cd "$BLOODMAN_DATA" && pwd -P)/work; rm -rf "$T"; mkdir -p "$T"
PORT=${PORT:-18080}
# A host to allow, and words of its first page.
WEB=${WEB:-example.com}; WORDS=${WORDS:-Example Domain}
good=0; bad=0
check() { # NAME WANTED GOT
  if [[ "$3" == *"$2"* ]]; then good=$((good + 1)); echo "ok    $1"; else bad=$((bad + 1)); echo "WRONG $1: wanted '$2', got '${3:0:400}'"; fi
}
is() { if [ "$2" = "$3" ]; then good=$((good + 1)); echo "ok    $1"; else bad=$((bad + 1)); echo "WRONG $1: wanted '$2', got '${3:0:400}'"; fi; }
tty() { # runs a command line in a terminal
  python3 - "$@" <<'P'
import os, pty, sys
out = b''
def read(fd):
    global out
    d = os.read(fd, 4096); out += d; return d
code = pty.spawn(sys.argv[1:], read, lambda fd: b'')
sys.exit(os.waitstatus_to_exitcode(code))
P
}

ready() { # SETUP is a command for the machine, such as one that adds a certificate
  "$B" machine start --cpus 4 --memory 2g --share "$T" 2>&1
  [ -n "${SETUP:-}" ] && "$B" machine shell sh -c "$SETUP" < "${SETUP_INPUT:-/dev/null}"
  return 0
}

containers() {
  check "starts and says so" "running" "$(ready; "$B" machine status)"
  is "pull" 0 "$("$B" pull alpine nginx:alpine >/dev/null 2>&1; echo $?)"
  is "runs the image for this processor" "aarch64" "$("$B" run --rm alpine uname -m 2>&1)"
  is "exit code" 7 "$("$B" run --rm alpine sh -c 'exit 7'; echo $?)"
  is "a program that is not there" 127 "$("$B" run --rm alpine nothing 2>/dev/null; echo $?)"
  is "output and errors stay apart" "out" "$("$B" run --rm alpine sh -c 'echo out; echo err >&2' 2>/dev/null)"
  is "input" "abc" "$(printf abc | "$B" run --rm -i alpine cat)"
  is "input of 3 MB and back" "$(head -c 3000000 /dev/zero | cksum)" "$(head -c 3000000 /dev/zero | "$B" run --rm -i alpine cat | cksum)"
  check "a terminal" "/dev/pts/0" "$(tty "$B" run --rm -t alpine tty </dev/null)"
  is "environment by name, and from a file" "1 2 3" "$(echo 'B=2' > "$T/env"; A=1 "$B" run --rm -e A --env-file "$T/env" -e 'C=3' alpine sh -c 'echo $A $B $C')"

  echo there > "$T/file"; mkdir -p "$T/a dir"; ln -sfn "$T/a dir" "$T/link"
  is "a file of the Mac" "there" "$("$B" run --rm -v "$T:/w" alpine cat /w/file)"
  is "a relative path" "there" "$(cd "$T" && "$B" run --rm -v ./file:/f:ro alpine cat /f)"
  "$B" run --rm -v "$T/link:/w" alpine sh -c 'echo new > /w/made; mkdir /w/d; ln -s made /w/l; chmod 700 /w/made'
  is "writes reach the Mac, through a link and a space" "new made" "$(cat "$T/a dir/made") $(readlink "$T/a dir/l")"
  is "and belong to this person" "$(id -u)" "$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_uid)' "$T/a dir/made")"
  check "read-only" "Read-only" "$("$B" run --rm -v "$T:/w:ro" alpine touch /w/x 2>&1)"
  check "a directory that is not shared" "cannot see" "$("$B" run --rm -v /usr:/w alpine true 2>&1)"
  check "a directory that is not there" "does not exist" "$("$B" run --rm -v "$T/none:/w" alpine true 2>&1)"
  is "a directory of the machine itself, from a shell in it" "fine" "$("$B" machine shell bloodman run --rm -v /root:/d alpine echo fine 2>&1)"
  is "a named volume" "kept" "$("$B" run --rm -v vol:/v alpine sh -c 'echo kept > /v/f; chown 7:7 /v/f'; "$B" run --rm -v vol:/v alpine cat /v/f)"

  "$B" run -d --name web -p "$PORT:80" nginx:alpine >/dev/null
  check "a published port" "Welcome to nginx" "$(curl -s --noproxy '*' --retry 5 --retry-all-errors --max-time 20 "http://127.0.0.1:$PORT/")"
  check "ps" "web" "$("$B" ps)"
  check "logs" "GET /" "$(sleep 1; "$B" logs web 2>&1)"
  check "exec" "nginx" "$("$B" exec web nginx -v 2>&1)"
  is "exec passes variables on" "1 2 3 4" "$(X=1 Y=2 "$B" exec -e X --env Y --env=C=3 -e D=4 web sh -c 'echo $X $Y $C $D')"
  is "input of exec" "xyz" "$(printf xyz | "$B" exec -i web cat)"
  check "the same port twice" "listen on port" "$("$B" run --rm -p "$PORT:80" nginx:alpine 2>&1)"
  check "and the first still answers" "Welcome to nginx" "$(curl -s --noproxy '*' --max-time 20 "http://127.0.0.1:$PORT/")"
  python3 -m http.server --directory "$T/a dir" --bind 0.0.0.0 $((PORT + 1)) >/dev/null 2>&1 & local other=$!
  sleep 1
  check "a port that the Mac uses" "cannot be opened" "$("$B" run --rm -p "$((PORT + 1)):80" alpine true 2>&1)"
  check "a container reaches the Mac" "Directory listing" "$("$B" run --rm alpine wget -qO- "http://host.docker.internal:$((PORT + 1))/" 2>&1)"
  kill $other
  is "stop frees the port" "web 7" "$("$B" stop web) $(curl -s --noproxy '*' --max-time 5 "http://127.0.0.1:$PORT/"; echo $?)"
  check "start again" "Welcome to nginx" "$("$B" start web >/dev/null; curl -s --noproxy '*' --retry 5 --retry-all-errors --max-time 20 "http://127.0.0.1:$PORT/")"
  # QEMU keeps the file of a connection for a while after its end, and more than 1024 open files once stopped the machine for good.
  seq 2000 | xargs -P 20 -I{} curl -s --noproxy '*' --max-time 2 -o /dev/null "http://127.0.0.1:$PORT/" 2>/dev/null
  check "answers after many connections" "Welcome to nginx" "$(curl -s --noproxy '*' --retry 20 --retry-delay 2 --retry-all-errors --max-time 5 "http://127.0.0.1:$PORT/")"
  is "rm" "web" "$("$B" rm -f web)"

}

build() {
  local c="$T/context" r="127.0.0.1:$((PORT + 2))"; mkdir -p "$c/sub"; echo one > "$c/sub/one"; echo no > "$c/left.out"; echo "*.out" > "$c/.dockerignore"; ln -s one "$c/sub/link"
  echo "on the Mac" > "$HOME/.bloodman-test-secret"
  ready
  cat > "$c/Dockerfile" <<'D'
FROM alpine AS first
ARG FROM_MAC
RUN echo "$FROM_MAC" > /arg
RUN --mount=type=secret,id=file --mount=type=secret,id=var,env=WORD cat /run/secrets/file > /file; echo "$WORD" > /word
FROM alpine
COPY --from=first /arg /file /word /got/
COPY . /all
CMD ["sh", "-c", "cat /got/arg /got/file /got/word /all/sub/link; ls /all"]
D
  is "builds a directory of the Mac" 0 "$(cd "$c" && FROM_MAC=arg VAR=var "$B" build -t made --build-arg FROM_MAC --secret "id=file,src=$HOME/.bloodman-test-secret" --secret id=var,env=VAR . > "$T/built" 2>&1; echo $?)"
  check "the second time nothing is done again" "done before" "$("$B" build --build-arg FROM_MAC=arg "$c" 2>&1)"
  rm -f "$HOME/.bloodman-test-secret"
  is "with its variables, secrets and links" "arg on the Mac var one Dockerfile sub" "$("$B" run --rm made 2>&1 | xargs)"
  is "a Dockerfile from the input" "typed" "$(printf 'FROM alpine\nCMD echo typed\n' | "$B" build -q -t typed - >/dev/null && "$B" run --rm typed)"
  is "a Dockerfile elsewhere" "elsewhere" "$(printf 'FROM alpine\nCMD echo elsewhere\n' > "$T/other.txt"; cd "$T" && "$B" build -q -t other -f other.txt context >/dev/null && "$B" run --rm other)"
  check "a directory that is not shared" "cannot see" "$("$B" build /usr 2>&1)"
  mkdir -p "$T/auth"; echo 'user:$2b$05$nREtmj0/EIZzQ9tdsmnEbuglna.BQE7al2kjWXc28ROTuw8T87q/y' > "$T/auth/htpasswd"
  "$B" run -d --name registry -p "$r:5000" -v "$T/auth:/auth:ro" -e REGISTRY_AUTH=htpasswd -e REGISTRY_AUTH_HTPASSWD_REALM=x -e REGISTRY_AUTH_HTPASSWD_PATH=/auth/htpasswd registry:2 >/dev/null 2>&1; sleep 1
  "$B" tag made "$r/made"
  check "no push without a login" "bloodman login" "$("$B" push "$r/made" 2>&1)"
  check "a wrong password" "does not take" "$(echo wrong | "$B" login -u user --password-stdin "$r" 2>&1)"
  check "login" "logged in to $r" "$(echo 'pass word' | "$B" login -u user --password-stdin "$r" 2>&1)"
  is "the login is for its owner only" 600 "$(stat -f %Lp "$BLOODMAN_DATA/logins.json" 2>&1)"
  is "push" 0 "$("$B" push "$r/made" > "$T/pushed" 2>&1; echo $?)"
  is "pull it again" "arg" "$("$B" rmi "$r/made" >/dev/null 2>&1; "$B" run --rm "$r/made" cat /got/arg 2>/dev/null)"
  check "logout" "logged out" "$("$B" logout "$r" 2>&1)"
  is "the machine keeps no login" "" "$("$B" machine shell find /var/lib/bloodman /root -type f -exec grep -l 'dXNlcjpwYXNz' {} + 2>/dev/null)"
  "$B" rm -f registry >/dev/null 2>&1
}

lifecycle() {
  ready
  "$B" run --rm --name int alpine sh -c 'trap "echo caught; exit 3" INT TERM; echo up; while :; do sleep 0.1; done' > "$T/int" 2>&1 & local p=$!
  for _ in $(seq 100); do grep -q up "$T/int" && break; sleep 0.1; done
  kill -TERM $p; wait $p
  is "a signal reaches the container, and its answer comes back" "3 caught" "$? $(tail -1 "$T/int")"
  "$B" run --rm --name lost alpine sleep 1000 & p=$!
  for _ in $(seq 100); do "$B" ps | grep -q lost && break; sleep 0.1; done
  kill -KILL $p; wait $p 2>/dev/null; sleep 1
  is "a command that is killed leaves no line blocked" "fine" "$("$B" run --rm alpine echo fine)"
  "$B" rm -f lost >/dev/null 2>&1

  "$B" run -d --name stays alpine sleep 1000 >/dev/null
  "$B" machine stop
  check "the machine stops" "stopped" "$("$B" machine status)"
  check "and comes back by itself, with its containers" "exited" "$("$B" ps -a 2>/dev/null)"
  "$B" rm stays >/dev/null
  mkdir -p "$T/other"; "$B" run -d --name far -v "$T:/w" alpine sleep 1000 >/dev/null; "$B" machine stop; "$B" machine start --share "$T/other" 2>/dev/null
  check "no empty directory in place of one that is not shared now" "not shared" "$("$B" start far 2>&1)"
  "$B" rm -f far >/dev/null; "$B" machine stop
  "$B" run --rm alpine echo one > "$T/one" 2>/dev/null & p=$!
  sleep 0.3; is "two commands while the machine starts" "one two" "$("$B" run --rm alpine echo two > "$T/two" 2>/dev/null; for _ in $(seq 100); do [ -s "$T/one" ] && break; sleep 0.1; done; echo $(cat "$T/one" "$T/two"))"
  wait $p
  # As after an update of Bloodman.
  older() { echo older > "$BLOODMAN_DATA/machine/version"; }
  "$B" run -d --name runs alpine sleep 1000 >/dev/null; older
  check "an update ends no container" "runs" "$("$B" ps 2>&1)"
  check "and a command that fails says what to do" "machine stop" "$("$B" run --rm alpine false 2>&1)"
  "$B" rm -f runs >/dev/null 2>&1; "$B" ps >/dev/null 2>&1; "$B" machine shell sleep 1000 </dev/null & p=$!; sleep 1; older
  is "nor what runs in the machine itself" "" "$("$B" ps 2>&1 | grep updated)"
  kill $p; wait $p 2>/dev/null; sleep 1
  check "an idle machine starts again" "was updated" "$("$B" ps 2>&1)"
  is "once" "" "$("$B" ps 2>&1 | grep updated)"
  check "another time zone and language change nothing" "running" "$(TZ=America/New_York LC_ALL=de_DE.UTF-8 "$B" machine status)"
  local state="$BLOODMAN_DATA/machine/state.json" vm
  vm=$(sed 's/.*"vm": *\([0-9]*\).*/\1/' "$state"); kill -9 "$(sed 's/.*"keeper": *\([0-9]*\).*/\1/' "$state")"; "$B" machine stop
  is "a machine without its keeper is stopped too" "gone" "$(case "$(ps -o stat= -p "$vm")" in (""|Z*) echo gone;; (*) echo "$vm runs";; esac)"
  ready
  check "the clock" "ok" "$(a=$("$B" run --rm alpine date +%s); b=$(date +%s); d=$((b - a)); [ ${d#-} -le 3 ] && echo ok || echo "$a $b")"
}

sandbox() {
  local w="$T/project"; mkdir -p "$w"; cd "$w"
  git init -q .; git config user.email t@example.com; git config user.name t; echo one > a; git add a; git commit -qm one; git config core.hooksPath Hooks
  ready; export KEY_FOR_TEST=the-real-key
  local small="--memory 1g --cpus 2"
  check "a sandbox runs" "Linux" "$("$B" sandbox run --rm $small alpine uname -a 2>&1)"
  is "starts in the background" 0 "$("$B" sandbox run -d --name box $small --allow "$WEB" --key "mine=api.example.com,x-api-key,KEY_FOR_TEST" alpine/git >/dev/null; echo $?)"
  check "ps shows it" "sandbox" "$("$B" ps)"
  is "sees the project at its path" "$w one" "$("$B" exec box sh -c 'echo $PWD $(cat a)')"
  is "writes reach the Mac" "two" "$("$B" exec box sh -c 'echo two > b'; cat b)"
  "$B" kill -s box nobody >/dev/null 2>&1
  check "the value of an option is no name" "running" "$("$B" ps | grep box)"
  local short; short=$("$B" inspect box | sed -n 's/.*"id": *"\(..\).*/\1/p' | head -1)
  "$B" run -d --name "$short" -e "WHO=$short" alpine sleep 1000 >/dev/null
  is "a container's name goes before the start of a sandbox's ID" "$short" "$("$B" exec "$short" sh -c 'echo $WHO')"
  is "and only it is removed" "$short box" "$("$B" rm -f "$short") $("$B" ps | awk '{print $NF}' | grep box)"
  check "one name for a container or a sandbox" "already" "$("$B" run --rm --name box alpine true 2>&1)"
  is "exit code" 9 "$("$B" exec box sh -c 'exit 9'; echo $?)"
  is "variables by name" "hush" "$(TOKEN=hush "$B" exec -e TOKEN box sh -c 'echo $TOKEN')"
  is "input" "abc" "$(printf abc | "$B" exec -i box cat)"
  check "no network but the proxy" "nothing" "$("$B" exec box sh -c 'unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY; wget -T 5 -qO- http://1.1.1.1/ || echo nothing' 2>&1)"
  check "not the Mac either" "nothing" "$("$B" exec box sh -c 'unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY; wget -T 5 -qO- http://10.0.2.2:22/ || echo nothing' 2>&1)"
  check "an allowed host" "$WORDS" "$("$B" exec box wget -T 20 -qO- "http://$WEB/" 2>&1)"
  check "another host" "403" "$("$B" exec box sh -c 'wget -T 20 -qO- http://example.org/' 2>&1)"
  check "the log of both" "deny example.org:80" "$("$B" sandbox log box)"
  check "allow while it runs" "allow example.org:80" "$("$B" sandbox allow box example.org; "$B" exec box wget -T 20 -qO- http://example.org/ >/dev/null 2>&1; "$B" sandbox log box)"

  "$B" exec box date -s @1700000000 >/dev/null; sleep 7
  local apart=$(($("$B" exec box date +%s) - $(date +%s)))
  is "its clock is put right, as after the Mac slept" "yes" "$([ "${apart#-}" -le 2 ] && echo yes || echo "$apart seconds apart")"

  # What an agent could plant in Git's data to run on the Mac. In the sandbox it goes to a layer of
  # its own, and the lower layer is attacked right through the shared directory.
  "$B" exec box sh -c 'git config core.fsmonitor "touch /tmp/owned"; echo bad > .git/hooks/post-commit; git add b; git commit -qm two' 2>&1
  is "a commit in the sandbox stays there" "one" "$(git log --format=%s)"
  # A bind mount leaves out the layer. The share itself cannot be mounted a second time.
  is "the shared directory without the layer" "in" "$("$B" exec box sh -c 'mkdir -p /raw && mount --bind "$PWD" /raw && cd /raw && [ -f .git/HEAD ] && ! grep -q "touch /tmp/owned" .git/config && echo in' 2>&1)"
  "$B" exec box sh -c 'cd /raw || exit
    echo bad >> .git/config; echo bad > .git/hooks/x; rm -f .git/HEAD; mv .git gone; chmod 777 .git/config
    ln .git/config second && echo bad >> second; mkdir .GIT/hooks/y; mkdir hooks; echo bad > hooks/pre-commit; echo bad > .Git/config.worktree' >/dev/null 2>&1
  is "Git's data cannot be changed" "clean" "$(grep -qx bad .git/config && echo config; [ -e .git/hooks/x ] && echo hook; [ -e .git/hooks/y ] && echo dir; [ -e Hooks ] && echo planted; [ -e second ] && echo link; [ -e .git/config.worktree ] && echo worktree; [ -f .git/HEAD ] || echo head; git status >/dev/null || echo broken; echo clean)"
  "$B" exec box sh -c 'cp /bin/busybox tool; chmod 755 tool; chmod 4755 tool; chmod 2755 tool' 2>/dev/null
  is "no setuid files in the shared directory" "-rwxr-xr-x" "$(ls -l tool | cut -c1-10)"
  local refused=$("$B" exec box sh -c "(printf 'TRACE /mine/x HTTP/1.1\r\nHost: x\r\n\r\n'; sleep 1) | nc bloodman.internal 3128" | head -1 | tr -d '\r')
  is "no request that is sent back with the key" "HTTP/1.1 405 Method Not Allowed" "$refused"
  is "a link does not lead out" "no" "$(echo secret > "$T/secret"; "$B" exec box sh -c "ln -s '$T/secret' out; cat out 2>/dev/null || echo no")"

  is "stop and start keep the disk" "kept" "$("$B" exec box sh -c 'echo kept > /root/f'; "$B" stop box >/dev/null; "$B" start box >/dev/null; "$B" exec box cat /root/f)"
  check "the machine is not needed" "Linux" "$("$B" machine stop; "$B" exec box uname)"
  is "nor is it started for a name" "stopped" "$("$B" logs "$short" >/dev/null; "$B" machine status | head -1)"
  is "rm" "box" "$("$B" rm -f box)"

  # Git data under other names: a worktree layout around a bare repository, and a Git directory elsewhere.
  local l="$T/layout"; mkdir -p "$l/apart" "$l/tree"; git init -q --bare "$l/.bare"; echo 'gitdir: ./.bare' > "$l/.git"; git init -q --separate-git-dir="$l/meta" "$l/apart"
  mkdir -p "$l/.bare/worktrees/tree"; echo "gitdir: $l/.bare/worktrees/tree" > "$l/tree/.git"; echo ../.. > "$l/.bare/worktrees/tree/commondir"; echo ref: refs/heads/t > "$l/.bare/worktrees/tree/HEAD"
  git_data() { cat "$l/.bare/config" "$l/meta/config" "$l/.git" "$l/apart/.git" "$l/tree/.git" "$l/.bare/worktrees/tree/commondir" | cksum; ls "$l/.bare/hooks" "$l/meta/hooks" | cksum; }
  local before; before=$(git_data)
  "$B" sandbox run -d --name layout --workspace "$l" $small alpine/git >/dev/null
  is "Git works there too" "inside" "$("$B" exec -w "$l/apart" layout sh -c 'git config --global safe.directory "*"; git config user.name inside && git config user.name' 2>&1)"
  "$B" exec layout sh -c '
    mkdir -p /raw && mount --bind "$PWD" /raw && cd /raw || exit
    for d in .bare meta .BARE Meta; do echo "[core]" >> $d/config; echo bad > $d/hooks/pre-commit; mv $d $d.old; done
    for f in .git apart/.git tree/.git; do echo "gitdir: /tmp" > $f; rm -f $f; done; echo /tmp > .bare/worktrees/tree/commondir; mv tree tree.old; mv apart apart.old
    git init -q --bare fresh; mkdir -p trap/.git; mkfifo trap/.git/config' >/dev/null 2>&1
  is "Git data is protected under any name" "$before" "$(git_data)"
  "$B" stop layout 2> "$T/said" >/dev/null
  check "a new bare repository is reported" "layout/fresh." "$(cat "$T/said")"
  "$B" rm -f layout >/dev/null
  is "nothing is left running" "" "$(pgrep -fl "${T%/work}/containers" | head -3)"
  cd /
}

# Compose, options from a file, networks, UDP and events.
files() {
  local c="$T/shop"; mkdir -p "$c/image"; ready
  printf 'FROM alpine\nCMD ["sh", "-c", "while :; do printf \\"HTTP/1.0 200 OK\\\\r\\\\n\\\\r\\\\n$(cat /page) $WORD\\" | nc -l -p 80; done"]\n' > "$c/image/Dockerfile"
  echo page > "$c/page"; echo "WORD=from-env" > "$c/.env"
  cat > "$c/compose.yaml" <<Y
services:
  web:
    build: image
    environment: [WORD]
    volumes: ["./page:/page:ro"]
    ports: ["127.0.0.1:$((PORT + 3)):80"]
    depends_on: {db: {condition: service_healthy}}
    stop_grace_period: 1s
  db:
    image: alpine
    command: sh -c 'sleep 0.5; echo ready > /data/ready; exec sleep 600'
    init: true
    stop_grace_period: 1s
    volumes: [data:/data]
    healthcheck: {test: [CMD, test, -e, /data/ready], interval: 100ms, retries: 50}
volumes: {data: {}}
Y
  C() { (cd "$c" && "$B" compose "$@"); }
  is "compose config" "db web" "$(echo $(C config --services 2>&1 | sort))"
  is "compose up" 0 "$(C up -d > "$T/up" 2>&1; echo $?)"
  is "a service with a file of the Mac and a variable" "page from-env" "$(curl -s --noproxy 127.0.0.1 --retry 5 --retry-all-errors --max-time 20 "http://127.0.0.1:$((PORT + 3))/")"
  is "services by name" "page from-env" "$(C exec -T db wget -T 5 -qO- http://web/ 2>&1)"
  check "compose ps" "web" "$(C ps 2>&1)"
  check "events of containers" "start" "$("$B" events --since 5m --until now 2>&1)"
  is "compose down" "0 none" "$(C down -v > "$T/down" 2>&1; echo $?) $("$B" ps -a | grep -q shop && echo some || echo none)"

  "$B" run -d --name post -p "127.0.0.1:$((PORT + 4)):53/udp" perl:5-slim perl -MIO::Socket::INET -e '$s = IO::Socket::INET->new(Proto => "udp", LocalPort => 53) or die; while (1) { $s->send($t) if defined $s->recv($t, 70000) }' >/dev/null 2>&1; sleep 1
  ask() { python3 - $((PORT + 4)) <<'P'
import os, socket, sys
good = 0
for size in (1, 20, 1400, 8000):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3); s.connect(("127.0.0.1", int(sys.argv[1]))); text = os.urandom(size)
    try: s.send(text); good += s.recv(70000) == text
    except OSError: pass
print(good)
P
  }
  is "a UDP port" 4 "$(ask)"
  check "the same UDP port twice" "$((PORT + 4))" "$("$B" run --rm -p "127.0.0.1:$((PORT + 4)):53/udp" alpine true 2>&1)"
  is "and it closes" "post 0" "$("$B" rm -f post) $(ask)"

  # Before this, nothing for Intel processors is in the machine.
  check "an Intel image, and words on the emulator" "getting the emulator for linux/amd64" "$("$B" run --rm --platform linux/amd64 alpine true 2>&1)"
  is "it runs as Intel" "x86_64 x86_64" "$(echo $("$B" run --rm --platform linux/amd64 alpine sh -c 'uname -m; apk --print-arch' 2>&1))"
  is "the name alone is ARM" "aarch64" "$("$B" run --rm alpine apk --print-arch 2>/dev/null)"
  is "an image only for Intel" "x86_64" "$("$B" run --rm amd64/alpine uname -m 2>/dev/null)"
  printf 'FROM alpine\nRUN apk --print-arch > /kind\n' | "$B" build -q --platform linux/amd64 -t intel - >/dev/null 2>&1
  is "a build for Intel" "x86_64" "$("$B" run --rm intel cat /kind 2>&1)"
  check "a sandbox refuses it" "A sandbox runs only images for linux/arm64" "$("$B" sandbox run --workspace none intel true 2>&1)"
  is "node for Intel" "x64 499999500000" "$("$B" run --rm --platform linux/amd64 node:22-slim node -e 'let s = 0; for (let i = 0; i < 1e6; i++) s += i; console.log(process.arch, s)' 2>/dev/null)"
  "$B" machine stop >/dev/null 2>&1
  is "after the machine started again" "x86_64" "$("$B" run --rm --platform linux/amd64 alpine uname -m 2>/dev/null)"

  printf 'image: alpine\ncommand: [sh, -c, "echo $$WORD; cat /page"]\nenvironment: {WORD: word}\nvolumes: ["./page:/page:ro"]\n' > "$c/run.yaml"
  is "run --file" "word page" "$(echo $("$B" run --rm --file "$c/run.yaml" 2>&1))"
  check "a list as YAML" "- " "$("$B" images --yaml 2>&1)"

  local w="$T/described"; mkdir -p "$w/sub"
  printf 'image: alpine\nmem_limit: 1g\ncpus: 2\ncommand: sleep 600\nx-bloodman: {workspace: .., allow: [%s]}\n' "$WEB" > "$w/sub/agent.yaml"
  local before; before=$(cksum < "$w/sub/agent.yaml")
  is "a sandbox from a file" 0 "$("$B" sandbox run -d --name described --file "$w/sub/agent.yaml" > "$T/said" 2>&1; echo $?)"
  is "with its directory" "agent.yaml" "$("$B" exec described ls "$w/sub" 2>&1)"
  check "and its hosts" "$WORDS" "$("$B" exec described wget -T 20 -qO- "http://$WEB/" 2>&1)"
  "$B" exec described sh -c 'cd "$0" && echo bad >> sub/agent.yaml; echo bad > sub/new && mv sub/new sub/agent.yaml; rm -f sub/agent.yaml; mv sub gone; chmod 777 sub/agent.yaml' "$w" >/dev/null 2>&1
  is "the directory itself, without a layer" "in" "$("$B" exec described sh -c 'mkdir -p /raw && mount --bind "$0" /raw && [ -f /raw/sub/agent.yaml ] && echo in' "$w" 2>&1)"
  "$B" exec described sh -c 'cd /raw || exit
    echo bad >> sub/agent.yaml; echo bad > sub/new && mv sub/new sub/agent.yaml; ln sub/agent.yaml second && echo bad >> second; rm -f sub/agent.yaml; mv sub gone; mv SUB gone; echo bad >> SUB/AGENT.yaml' >/dev/null 2>&1
  is "which it cannot change" "$before" "$(cksum < "$w/sub/agent.yaml" 2>&1)"
  is "but other files" "fine" "$("$B" exec described sh -c 'echo fine > "$0/sub/other"' "$w" 2>&1; cat "$w/sub/other")"
  "$B" rm -f described >/dev/null
}

[ "${PART:-containers}" = containers ] && containers
[ "${PART:-build}" = build ] && build
[ "${PART:-lifecycle}" = lifecycle ] && lifecycle
[ "${PART:-sandbox}" = sandbox ] && sandbox
[ "${PART:-files}" = files ] && files
"$B" machine stop
if [ -z "${KEEP:-}" ]; then "$B" machine rm --force; rm -rf "$BLOODMAN_DATA"; fi
echo "$good right, $bad wrong"
[ $bad = 0 ]
