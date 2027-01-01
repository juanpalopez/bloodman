#!/bin/bash
# Builds the same Dockerfiles with Bloodman and with Docker, pushes both to a registry and compares every file.
# usage: [PART=compare|own] e2e/build.sh out/bloodman    (as root, with Docker's own programs, python3 and access to Docker Hub)
# It compares with Docker 29.10.2. Older ones differ in some owners and modes.
# As another user it leaves out all that needs Docker.
set -u
V=$(realpath "$1"); HERE=$(dirname "$(realpath "$0")")
BOX=$(mktemp -d /tmp/bloodman-build.XXXX); export BLOODMAN_DATA=$BOX/data
export DOCKER_CONFIG=$BOX/docker; mkdir "$DOCKER_CONFIG"
P=${PORT:-15077}; R=127.0.0.1:$P; pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: ${2:0:3000}"; echo "  got:  ${3:0:3000}"; fi
}
has() { # name, words, text
  if [[ "$3" == *"$2"* ]]; then check "$1" yes yes; else check "$1" "...$2..." "$3"; fi
}
ROOT=; DAEMON=; [ "$(id -u)" = 0 ] && ROOT=yes
if [ $ROOT ]; then
dockerd --data-root "$BOX/dd" --exec-root "$BOX/exec" -H "unix://$BOX/s" -p "$BOX/pid" --bip 172.31.$((P % 100 + 2)).1/24 >"$BOX/log" 2>&1 &
DAEMON=$!
fi
end() { [ -n "${KEEP:-}" ] && { echo $BOX; kill $DAEMON; return; }; "$V" rm -f registry locked >/dev/null 2>&1; [ -z "$DAEMON" ] || { kill $DAEMON; wait $DAEMON 2>/dev/null; }; rm -rf --one-file-system "$BOX" 2>/dev/null; }
trap end EXIT
d() { docker -H "unix://$BOX/s" "$@"; }
[ -z $ROOT ] || for _ in $(seq 100); do d info >/dev/null 2>&1 && break; sleep 0.2; done
[ -z $ROOT ] || d pull -q alpine >/dev/null & "$V" pull alpine >/dev/null 2>&1; "$V" pull registry:2 >/dev/null 2>&1; wait $!
"$V" run -d --name registry -p "$R:5000" registry:2 >/dev/null || { echo "cannot start a registry"; exit 2; }
for _ in $(seq 50); do curl -s --noproxy 127.0.0.1 "http://$R/v2/" >/dev/null && break; sleep 0.1; done
"$V" tag alpine "$R/base"; "$V" push "$R/base" >/dev/null 2>"$BOX/e"; check "push an image that was pulled" "0 " "$? $(grep -i error "$BOX/e")"

# same NAME [OPTIONS]: builds the Dockerfile of the input in the directory $C with both, and compares the images.
C=$BOX/context; mkdir "$C"; n=0
# Four at a time, whose results `results` collects.
same() {
  n=$((n + 1)); cat >"$BOX/$n.Dockerfile"
  while [ "$(jobs -rp | wc -l)" -gt 4 ]; do sleep 0.05; done
  compare $n "$@" >"$BOX/$n.result" &
}
results() {
  for i in $(seq $n); do while [ ! -e "$BOX/$i.done" ]; do sleep 0.05; done; cat "$BOX/$i.result"; done
  all=$((all + n)); pass=$((pass + $(cat "$BOX"/*.result | grep -c '^ok')))
}
compare() {
  local n=$1 name=$2; shift 2; set -- -f "$BOX/$n.Dockerfile" "$@"
  (d build --provenance=false -q -t "$R/d$n" "$@" "$C" >"$BOX/$n.do" 2>"$BOX/$n.de" && d push -q "$R/d$n" >"$BOX/$n.do" 2>&1; echo $? >"$BOX/$n.dc") &
  "$V" build -t "$R/b$n" "$@" "$C" >"$BOX/$n.vo" 2>&1 && "$V" push "$R/b$n" >>"$BOX/$n.vo" 2>&1; local code=$?
  while [ ! -s "$BOX/$n.dc" ]; do sleep 0.05; done
  if [ "$(cat "$BOX/$n.dc")" != 0 ] || [ $code != 0 ]; then
    check "$name" "Docker ends with 0" "Docker ends with $(cat "$BOX/$n.dc"), Bloodman with $code: $(tail -n 3 "$BOX/$n.de" "$BOX/$n.vo")"; : >"$BOX/$n.done"; return; fi
  check "$name" same "$(python3 -I "$HERE/images.py" "$R" base "d$n" "b$n" 2>&1)"
  : >"$BOX/$n.done"
}
# refused NAME WORDS: neither builds the Dockerfile of the input, and Bloodman says why.
refused() {
  cat >"$C/Dockerfile"
  has "$1" "$2" "$("$V" build "$C" 2>&1 | tail -3)"
}

files() {
mkdir -p "$C/src/sub/deep" "$C/src/empty" "$C/odd" "$C/logs/keep"
echo one >"$C/src/one"; echo two >"$C/src/sub/two"; echo three >"$C/src/sub/deep/three.txt"; echo run >"$C/tool.sh"
echo log >"$C/logs/a.log"; echo log >"$C/logs/keep/b.log"; echo text >"$C/logs/c.txt"; echo no >"$C/secret.env"
echo 'a b' >"$C/odd/a b"; ln -s one "$C/src/link"; ln -s /etc/passwd "$C/src/far"; ln -s sub "$C/src/dirlink"
ln "$C/src/one" "$C/src/hard"
chmod 755 "$C/tool.sh"; chmod 4711 "$C/src/sub/two"; chmod 700 "$C/src/sub"; chmod 600 "$C/src/one"; [ -z $ROOT ] || chown 1234:2345 "$C/src/one"
printf '# left out\n*.env\nlogs/**/*.log\n!logs/keep\n' >"$C/.dockerignore"
(cd "$C/src" && tar -czf ../a.tar.gz --owner=7 --group=8 one sub link && tar -cf ../a.tar one && tar -cJf ../a.tar.xz sub && tar -cjf ../a.tar.bz2 one); gzip -c "$C/tool.sh" >"$C/plain.gz"
find "$C" -exec touch -h -d '2011-02-03 04:05:06' {} +

}
files

compare_all() {
same "what an image says about itself" <<'D'
FROM alpine
LABEL one=1 "two words"="a b" three='x "y"'
ENV A=1 B="two words" C=it\ is
ENV OLD some words  here
EXPOSE 80 53/udp 8000-8002
VOLUME /data ["/x"]
VOLUME ["/one", "/two"]
USER nobody:nobody
STOPSIGNAL SIGQUIT
HEALTHCHECK --interval=1m30s --timeout=3s --retries=4 CMD wget -q localhost || exit 1
SHELL ["/bin/ash", "-ec"]
ENTRYPOINT ["/bin/echo", "a"]
CMD echo $A
D
same "variables" --build-arg GIVEN=there --build-arg LATE=yes <<'D'
ARG TAG=latest
ARG LATE=no
FROM alpine:${TAG}
ARG GIVEN=x
ARG OWN=own
ARG TAG
ARG LATE
ENV A=${GIVEN}-${OWN}-${NONE:-none}-${GIVEN:+set}-$TAG B=$A C=\$A D='$A' E="$GIVEN" LATE=$LATE
ENV PATH=/opt/bin:$PATH
ENV F=${GIVEN#t} G=${GIVEN%e*} H=${GIVEN/e/E} I=${GIVEN//e/E}
WORKDIR /w/$GIVEN
RUN echo "$A $OWN $LATE" > "$GIVEN"
LABEL v=${A}
D
same "files of a RUN" <<'D'
FROM alpine
RUN mkdir -p /a/b && echo x > /a/b/c && ln -s c /a/b/d && ln /a/b/c /a/b/e && chmod 751 /a && chown 5:6 /a/b/c && mkfifo /a/p
RUN rm -r /a/b && mkdir /a/b && echo new > /a/b/n
RUN rm /etc/motd; rm -rf /var/cache; mv /a/b /a/z; chmod 700 /home
RUN true
RUN ["/bin/sh", "-c", "echo list > /list"]
D
same "working directory" <<'D'
FROM alpine
WORKDIR /a
WORKDIR b/c
WORKDIR /etc
WORKDIR ../usr/./new
USER 12:13
WORKDIR /user/own
RUN pwd > /tmp/pwd && id > /tmp/id
D
same "COPY of files and directories" <<'D'
FROM alpine
COPY tool.sh /
COPY tool.sh /bin/other
COPY tool.sh /new/dir/
COPY src /src
COPY src /src2/
COPY src/ /etc
COPY src/one src/sub /many/
COPY src/[^f]* /star/
COPY s*/o?e too?.sh /pattern/
COPY ["odd/a b", "/with space/"]
COPY src/link /linked
COPY src/dirlink /dirlinked
WORKDIR /rel
COPY . .
COPY src/one x
COPY src/one ./y/
D
same "COPY with owner, mode and exceptions" <<'D'
FROM alpine
COPY --chown=12:34 src /a
COPY --chown=nobody tool.sh /b
COPY --chown=daemon:mail tool.sh /new/c
COPY --chown=77 tool.sh /d
COPY --chmod=640 src /e
COPY --chmod=0755 --chown=1:2 src/one /f/g
COPY --exclude=*.txt --exclude=sub/two src /h
COPY --link tool.sh /i
USER 55
COPY tool.sh /j/k
D
same "COPY over what is there" <<'D'
FROM alpine
RUN mkdir -p /t/sub /real && ln -s /real /way && echo old > /t/one && chmod 711 /t /t/sub && chown 9:9 /t /t/sub && ln -s /etc/hosts /t/hard
COPY src /t
COPY tool.sh /way/
COPY src/one /way/deep/one
D
same "stages" --target last <<'D'
FROM alpine AS one
RUN mkdir -p /out/d && echo 1 > /out/1 && chown 3:4 /out/1 && chmod 750 /out/d && ln -s 1 /out/l
ENV KEPT=yes
CMD one
FROM one AS two
RUN echo 2 > /out/2
ENTRYPOINT ["/two"]
FROM alpine AS unused
RUN exit 1
FROM alpine AS last
COPY --from=two /out /got
COPY --from=0 /out/1 /file
COPY --from=two /out/l /l
COPY --from=two --chown=8:8 /out/ /owned/
COPY --from=alpine /etc/alpine-release /r
FROM alpine
RUN exit 1
D
same "modes of new directories" <<'D'
FROM alpine AS a
RUN mkdir -p /o/d && chown 5:6 /o/d && chmod 700 /o/d && ln -s d /o/l && touch -d '2011-01-01 00:00:00' /o/d
FROM alpine
COPY src/sub /x
COPY --chmod=711 src/sub /y
COPY src/sub /z/w/
COPY --chown=4:5 src/sub /v
COPY --from=a /o/d /s
COPY --from=a /o/d /s2/v/
COPY --from=a /o/l /s3
COPY --from=a /o /s4
ADD src/sub /x2
D
same "an image from nothing" <<'D'
FROM alpine AS b
RUN cp /bin/busybox /tmp/busybox
FROM scratch
COPY --from=b /tmp/busybox /
COPY src /src
WORKDIR /w
ENTRYPOINT ["/busybox"]
D
same "here-documents" --build-arg A=arg <<'D'
# syntax=docker/dockerfile:1
FROM alpine
ARG A
RUN <<EOF
echo "$A" > /one
echo second >> /one
EOF
RUN <<-'END' cat > /two
	tab $A
	END
RUN <<EOF
#!/bin/ash -e
echo $0 | wc -l > /three
EOF
COPY <<EOF /four
a $A \$A "q"
EOF
COPY <<"EOF" <<second /five/
raw $A
EOF
other
second
RUN cat <<a - <<b > /six; echo ok >> /six
in a
a
in b
b
D
same "comments and long lines" <<'D'
# escape=`

FROM alpine
RUN echo a `
  # a comment inside

  b > /a
env X=1 `
    Y=2
run echo 'x # y' > /b
CMD ["a", `
  "b"]
D
same "ADD unpacks archives" <<'D'
FROM alpine
ADD a.tar.gz /gz/
ADD a.tar /tar
ADD a.tar.bz2 a.tar.xz /both/
ADD plain.gz /plain/
ADD src /dir
ADD --chown=5:5 a.tar /owned/
COPY a.tar /copied/
D
same "ENTRYPOINT forgets the CMD of the image below" <<'D'
FROM alpine
ENTRYPOINT ["x"]
D
same "labels from the command line" --label a=1 --label b="two words" <<'D'
FROM alpine
LABEL a=0 c=3
D
same "file capabilities and other attributes" <<'D'
FROM alpine
ENV LD_PRELOAD=
RUN mkdir /sticky && chmod 1777 /sticky && chmod 2755 /sticky && touch -d '2012-01-01 00:00:00' /old && mkdir -p /y/z && touch -d '2013-01-01 00:00:00' /y/z
RUN head -c 3000000 /dev/zero > "/a long name $(printf '%0120d' 1)" && mkdir -p "/$(printf '%0100d' 1)/$(printf '%0100d' 2)/$(printf '%0100d' 3)" && echo ü > /größe
D
same "mounts of a RUN" <<'D'
FROM alpine AS other
RUN mkdir /o && echo other > /o/f
FROM alpine
RUN --mount=type=cache,target=/var/new/cache,id=c1 echo kept > /var/new/cache/f
RUN --mount=type=cache,target=/c,id=c1 cat /c/f > /from-cache
RUN --mount=type=bind,source=src,target=/mnt/src cat /mnt/src/sub/two > /from-bind
RUN --mount=type=bind,from=other,source=/o,target=/o cat /o/f > /from-other
RUN --mount=type=tmpfs,target=/t echo x > /t/x
RUN --network=none ls /sys/class/net > /net
D
results
}

# What only Bloodman is asked.
own() {
B=$BOX/b; mkdir -p "$B/sub"; echo file >"$B/f"
make() { cat >"$B/Dockerfile"; (cd "$B" && "$V" build "$@" . 2>&1); } # the Dockerfile of the input
run() { "$V" run --rm "$@" 2>&1; }
count() { ls "$BLOODMAN_DATA/$1" 2>/dev/null | grep -vcx none; } # an image without layers stands on "none"

one='FROM alpine
RUN cat /proc/sys/kernel/random/uuid > /time
COPY f /f
RUN cat /f'
make -t c1 <<<"$one" >/dev/null; id1=$(make -q -t c2 <<<"$one")
check "the same build again gives the same image" "$("$V" images | awk '/\/c1:/ { print $2 }')" "$(cut -c8-19 <<<"$id1")"
check "the ID alone is printed as output" "$id1" "$(cd "$B" && "$V" build . 2>/dev/null)"
touch "$B/f"; check "a new time alone changes nothing" "$id1" "$(make -q <<<"$one")"
t1=$(run c1 cat /time); echo other >"$B/f"; make -t c2 <<<"$one" >/dev/null
check "another file does the steps again from there" "$t1 other" "$(run c2 cat /time /f | xargs)"
make -t c2 --no-cache <<<"$one" >/dev/null; check "--no-cache does everything again" yes "$([ "$(run c2 cat /time)" != "$t1" ] && echo yes)"
check "build arguments count only where they are used" "1 2" "$(
  make -t a1 --build-arg X=1 <<<$'FROM alpine\nRUN cat /proc/sys/kernel/random/uuid >/t\nARG X\nRUN echo $X >/x' >/dev/null
  make -t a2 --build-arg X=2 <<<$'FROM alpine\nRUN cat /proc/sys/kernel/random/uuid >/t\nARG X\nRUN echo $X >/x' >/dev/null
  [ "$(run a1 cat /t)" = "$(run a2 cat /t)" ] && echo $(run a1 cat /x) $(run a2 cat /x))"
check "a Dockerfile from the input" "typed" "$(printf 'FROM alpine\nRUN echo typed >/x\nCMD cat /x\n' | "$V" build -q -t typed - >/dev/null && run typed)"
check "an image by its ID" "other" "$(run "$("$V" images | awk '/\/c2:/ { print $2 }')" cat /f)"
make -t p1 <<<$'FROM alpine\nONBUILD COPY f /on\nONBUILD RUN echo built >>/on' >/dev/null
check "ONBUILD" "other built" "$(make -t p2 <<<'FROM p1' >/dev/null; make -t p3 <<<'FROM p2' >/dev/null; run p3 cat /on | xargs)"
check "a name for two images moves on" "2" "$(make -t moved <<<$'FROM alpine\nCMD echo 1' >/dev/null; make -t moved <<<$'FROM alpine\nCMD echo 2' >/dev/null; run moved)"

echo "s3cret" >"$BOX/key"
out=$(ENVKEY=fromenv make -t s1 --no-cache --secret id=key,src="$BOX/key" --secret id=e,env=ENVKEY <<'D'
FROM alpine
RUN --mount=type=secret,id=key cat /run/secrets/key | wc -c > /n; stat -c %a /run/secrets/key >> /n
RUN --mount=type=secret,id=e,env=TOKEN echo ${#TOKEN} >> /n
RUN --mount=type=secret,id=none echo optional >> /n
RUN ls -a /run/secrets >> /n 2>/dev/null; env | grep -c TOKEN >> /n; true
D
)
check "secrets" "7 400 7 optional 0" "$(run s1 cat /n | xargs)"
check "secrets are in no file afterwards" "" "$(grep -rlE 's3cret|fromenv' "$BLOODMAN_DATA" 2>/dev/null)"
refused "a secret that is required" "is missing" <<<$'FROM alpine\nRUN --mount=type=secret,id=q,required=true true'
check "a proxy from the command line is not in the image" "http://p:1 0" "$(make -t px --build-arg http_proxy=http://p:1 <<<$'FROM alpine\nRUN echo $http_proxy >/p' >/dev/null; echo "$(run px cat /p) $(run px env | grep -c proxy)")"
python3 -I -m http.server -d "$B" -b 0.0.0.0 $((P + 2)) >/dev/null 2>&1 & WEB=$!; sleep 0.5
"$V" run -d --name files -v "$B:/b:ro" alpine sh -c 'while true; do { printf "HTTP/1.0 200 OK\r\n\r\n"; cat /b/f; } | nc -l -p 80; done' >/dev/null
ip=$("$V" inspect files | sed -n 's/.*"ip": "\(.*\)".*/\1/p')
check "the network of a RUN" "other" "$(make -t net <<<"FROM alpine
RUN wget -qO /x http://$ip/" >/dev/null; run net cat /x)"
"$V" rm -f files >/dev/null
sum=$(sha256sum "$B/f" | cut -d' ' -f1)
check "ADD downloads" "600 other" "$(make -t add <<<"FROM alpine
ADD --checksum=sha256:$sum http://127.0.0.1:$((P + 2))/f /dl/" 2>&1 >/dev/null; run add sh -c 'stat -c %a /dl/f; cat /dl/f' | xargs)"
refused "a download with another checksum" "has the digest" <<<"FROM alpine
ADD --checksum=sha256:${sum/[0-9]/a}  http://127.0.0.1:$((P + 2))/Dockerfile /x"
web=http://127.0.0.1:$((P + 2))/f
narrow() { make --no-cache --network "$1" <<<"FROM alpine
RUN --network=$2 wget -qO - $web && echo; ls /sys/class/net | xargs echo links: " | tail -4; }
has "a RUN cannot take the network of the machine" "--network host allows" "$(narrow bridge host)"
has "nor with --network none" "--network host allows" "$(narrow none host)"
has "nor get a network back" "links: lo" "$(narrow none default)"
has "with --network host it may" "other" "$(narrow host host)"
has "ADD downloads nothing with --network none" "has no network" "$(make --network none <<<"FROM alpine
ADD $web /x")"
kill $WEB

refused "a step that fails" "exit code 3" <<<$'FROM alpine\nRUN exit 3'
refused "an unknown instruction" "line 2" <<<$'FROM alpine\nRUNN true'
refused "a file that is not there" "nothere is not in" <<<$'FROM alpine\nCOPY nothere /'
refused "a file that .dockerignore leaves out" "left out" <<<$'FROM alpine\nCOPY secret.env /'
refused "a file above the directory" "is not in" <<<$'FROM alpine\nCOPY ../s /'
refused "a stage that comes later" "" <<<$'FROM alpine\nCOPY --from=late /x /\nFROM alpine AS late'
refused "an option that is not supported" "ssh" <<<$'FROM alpine\nRUN --mount=type=ssh true'
ln -s / "$B/root"; ln -s ../../../../etc "$B/up"
has "a link out of the directory stays inside" "nothing in there" "$(make <<<$'FROM alpine\nCOPY root/etc/shadow /x' | sed 's/is not in/nothing in there/')"
has "a link up stays inside" "nothing in there" "$(make <<<$'FROM alpine\nCOPY up/shadow /x' | sed 's/is not in/nothing in there/')"
rm "$B/root" "$B/up"; mkdir "$BOX/linked"; echo "hidden words" >"$BOX/hidden"; ln -s ../hidden "$BOX/linked/Dockerfile"
out=$("$V" build "$BOX/linked" 2>&1); check "a Dockerfile that is a link is not followed out" "1 0" "$? $(grep -ci hidden <<<"$out")"
ln -sf ../hidden "$BOX/linked/.dockerignore"; rm "$BOX/linked/Dockerfile"; echo "FROM alpine" >"$BOX/linked/real"; ln -s real "$BOX/linked/Dockerfile"
check "but one to a file beside it is" 0 "$("$V" build "$BOX/linked" >/dev/null 2>&1; echo $?)"
refused "a mount below /proc" "belongs to the kernel" <<<$'FROM alpine\nRUN --mount=type=tmpfs,target=/proc/sys/kernel true'
refused "a mount below /sys" "belongs to the kernel" <<<$'FROM alpine\nRUN --mount=type=cache,target=/a/../sys/fs true'
refused "a mount that a link leads to /proc" "belongs to the kernel" <<<$'FROM alpine\nRUN ln -s /proc/sys /p\nRUN --mount=type=tmpfs,target=/p/kernel true'
refused "a mount that a link leads to /sys" "belongs to the kernel" <<<$'FROM alpine\nRUN ln -s /sys /p\nRUN --mount=type=bind,target=/p/kernel,source=src true'
make -t lnk <<<$'FROM alpine\nRUN ln -s /proc /p' >/dev/null
has "nor a volume of run" "belongs to the kernel" "$(run -v "$B:/p/sys" lnk true)"
check "a volume in /sys that is meant" ok "$(run -v /sys/fs/cgroup:/sys/fs/cgroup:ro alpine echo ok)"
rm -f /tmp/bloodman-escape
make -t esc <<<$'FROM alpine\nRUN ln -s /tmp /t && ln -s ../../../../../../tmp /u && ln -s /proc/1/root/tmp /v\nCOPY f /t/bloodman-escape\nCOPY f /u/bloodman-escape2\nWORKDIR /t/made' >/dev/null
check "links in an image lead nowhere else" $'no\nother\nother' "$([ -e /tmp/bloodman-escape ] || [ -e /tmp/bloodman-escape2 ] || [ -e /tmp/made ] || echo no; run esc cat /tmp/bloodman-escape /tmp/bloodman-escape2)"
check "a RUN has the limits of a container" "$(run alpine grep -E 'Cap|Seccomp:|NoNew' /proc/self/status)" "$(make -t lim <<<$'FROM alpine\nRUN grep -E "Cap|Seccomp:|NoNew" /proc/self/status >/s' >/dev/null; run lim cat /s)"

"$V" build -q --no-cache "$B" >/dev/null 2>&1 & "$V" build -q --no-cache "$B" >/dev/null 2>&1 & wait $! ; wait %% 2>/dev/null
printf 'FROM alpine\nRUN trap "" TERM INT; echo in; while true; do sleep 1; done\n' >"$B/Dockerfile"
check "Ctrl-C ends a build" "True True" "$(python3 -I -c '
import signal, subprocess, sys, time
for s in (signal.SIGTERM, signal.SIGINT):
    p = subprocess.Popen(sys.argv[1:], stderr=subprocess.PIPE, start_new_session=True, preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))
    while p.stderr.readline() not in (b"in\n", b""): pass
    p.send_signal(s)
    print(b"was stopped" in p.communicate(timeout=5)[0 + 1], end=" ")' "$V" build --no-cache "$B" 2>&1 | sed 's/ $//')"
check "nothing is left behind" "1 0 0" "$(count containers) $(count tmp) $(grep -c "$BLOODMAN_DATA/tmp" /proc/mounts)"

# Logins.
HASH='$2b$05$nREtmj0/EIZzQ9tdsmnEbuglna.BQE7al2kjWXc28ROTuw8T87q/y'
mkdir "$BOX/auth"; echo "user:$HASH" >"$BOX/auth/htpasswd"; L=127.0.0.1:$((P + 1)); T=127.0.0.1:$((P + 3))
"$V" run -d --name locked -p "$L:5000" -v "$BOX/auth:/auth:ro" -e REGISTRY_AUTH=htpasswd -e REGISTRY_AUTH_HTPASSWD_REALM=x -e REGISTRY_AUTH_HTPASSWD_PATH=/auth/htpasswd registry:2 >/dev/null
python3 -I "$HERE/token.py" $((P + 3)) "$R" & DOOR=$!; sleep 1
for where in "$L" "$T"; do
  kind=$([ "$where" = "$L" ] && echo "a password" || echo "tokens"); "$V" tag c1 "$where/team/app:1"
  has "$kind: no push without a login" "bloodman login $where" "$("$V" push "$where/team/app:1" 2>&1)"
  has "$kind: a wrong password" "does not take this" "$(echo wrong | "$V" login -u user --password-stdin "$where" 2>&1)"
  check "$kind: login" "logged in to $where as user" "$(echo 'pass word' | "$V" login -u user --password-stdin "$where" 2>/dev/null)"
  check "$kind: push" 0 "$("$V" push "$where/team/app:1" >"$BOX/e" 2>&1; echo $?)"
  "$V" rmi "$where/team/app:1" >/dev/null
  check "$kind: pull it again" "$t1" "$(run "$where/team/app:1" cat /time | tail -1)"
  "$V" tag "$where/team/app:1" "$where/team/other"
  has "$kind: a layer in the registry is not sent again" "taken over from team/app" "$("$V" push "$where/team/other" 2>&1)"
  check "$kind: logout" "logged out of $where 1" "$("$V" logout "$where") $("$V" push "$where/team/new" >/dev/null 2>&1; echo $?)"
done
check "the login is for its owner only" 600 "$(stat -c %a "$BLOODMAN_DATA/logins.json")"
has "no password on the command line" "not taken from the command line" "$("$V" login -u user -p x "$L" 2>&1)"
if [ $ROOT ]; then
echo 'pass word' | d login -u user --password-stdin "$L" >/dev/null 2>&1
check "the login of docker login" 0 "$("$V" push "$L/team/other" >/dev/null 2>&1; echo $?)"
fi
kill $DOOR

"$V" tag c1 "$R/c1"; digest=$("$V" push "$R/c1" 2>/dev/null | tail -1)
[ -z $ROOT ] || check "Docker runs a pushed image" "$t1" "$(d run --rm "$R/c1" cat /time 2>/dev/null)"
[ -z $ROOT ] || check "push prints the digest" "$R/c1@$digest" "$(d inspect -f '{{index .RepoDigests 0}}' "$R/c1")"
"$V" rmi -f c1 c2 "$R/c1" >/dev/null 2>&1
"$V" builder prune >/dev/null 2>&1; check "prune keeps what images need" "$t1" "$(run "$T/team/other" cat /time)"
"$V" rm -f registry locked >/dev/null
for i in $("$V" images | awk 'NR > 1 { print $2 }'); do "$V" rmi -f "$i" >/dev/null 2>&1; done; "$V" builder prune >/dev/null 2>&1
check "without images nothing is kept" "0 0 0" "$(count layers) $(count blobs) $(count cache)"
}

case ${PART:-all} in compare) compare_all ;; own) own ;; *) [ -z $ROOT ] || compare_all; own ;; esac
echo; echo "$pass of $all checks passed"; [ $pass = $all ]
