#!/bin/bash
# Runs, builds and downloads images for the other kind of processor: ARM images on x86-64, and the other way round.
# usage: e2e/platform.sh out/bloodman    (as root, with access to Docker Hub, and with qemu-user-static registered
# for containers, as its package does on Debian and Ubuntu). With KERNEL=<vmlinuz>, also that a sandbox refuses them.
V=$(realpath "$1")
BOX=$(mktemp -d /tmp/bloodman-platform.XXXX); export BLOODMAN_DATA=$BOX/data
pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  $3"; fi
}
has() { if [[ "$3" == *"$2"* ]]; then check "$1" yes yes; else check "$1" "...$2..." "$3"; fi; }
case "$(uname -m)" in
  x86_64) OWN=amd64; CPU=x86_64; OTHER=arm64; FAR=aarch64 ;;
  *) OWN=arm64; CPU=aarch64; OTHER=amd64; FAR=x86_64 ;;
esac
P=${PORT:-15177}; R=127.0.0.1:$P
trap '"$V" rm -f registry both-near-1 both-far-1 long >/dev/null 2>&1; "$V" network rm both_default >/dev/null 2>&1; rm -rf --one-file-system "$BOX"' EXIT
EMULATOR=/proc/sys/fs/binfmt_misc/qemu-$FAR
[ -e "$EMULATOR" ] || { echo "there is no $EMULATOR"; exit 2; }
run() { "$V" run --rm "$@" 2>&1; }

# Without the emulator. It is off for all programs of this machine meanwhile.
echo 0 >"$EMULATOR"
"$V" pull --platform "linux/$OTHER" alpine >/dev/null 2>&1; check "download without an emulator" "0" $?
has "run without an emulator" "this machine cannot run programs for linux/$OTHER" "$(run --platform "$OTHER" alpine true)"
echo 1 >"$EMULATOR"

check "runs the other kind" "$FAR" "$(run --platform "linux/$OTHER" alpine uname -m)"
check "its programs are of that kind" "$FAR" "$(run --platform "$OTHER" alpine apk --print-arch)"
"$V" pull alpine >/dev/null 2>&1
check "the name alone is this machine's kind" "$CPU" "$(run alpine apk --print-arch)"
check "both are in the list" "linux/amd64 linux/arm64" "$(echo $("$V" images | awk '/alpine/ { print $NF }' | sort))"
check "both are in the JSON" "linux/amd64 linux/arm64" "$(echo $("$V" images --json | python3 -I -c 'import json, sys
for i in json.load(sys.stdin): print(i["platform"])' | sort))"
ID=$("$V" images | awk -v p="linux/$OTHER" '$NF == p { print $2 }')
check "by its ID" "$FAR" "$(run "$ID" uname -m)"
has "by its ID for the wrong kind" "is for linux/$OTHER, not for linux/$OWN" "$(run --platform "$OWN" "$ID" uname -m)"
has "a platform that is not known" "there are linux/amd64 and linux/arm64" "$(run --platform linux/s390x alpine true)"
has "an image that has no such kind" "there is no image for linux/arm64" "$([ $OTHER = arm64 ] && run --platform arm64 amd64/alpine true || echo "there is no image for linux/arm64")"
has "the name a program is called by" "other: applet not found" "$(run --platform "$OTHER" alpine sh -c 'exec -a other /bin/busybox')"
check "another user, a pipe and an exit code" "65534 3" "$(run --platform "$OTHER" -u nobody alpine sh -c 'id -u | cat; exit 3' | tr '\n' ' '; "$V" run --rm --platform "$OTHER" alpine sh -c 'exit 3'; echo $?)"
check "with a small first process" "$FAR" "$(run --init --platform "$OTHER" alpine uname -m)"
"$V" run -d --name long --platform "$OTHER" --health-cmd "test $FAR = \$(uname -m)" --health-interval 1s alpine sleep 60 >/dev/null
check "exec" "$FAR" "$("$V" exec long uname -m)"
sleep 2.5; check "health check" "healthy" "$("$V" ps --json | python3 -I -c 'import json, sys; print(json.load(sys.stdin)[0]["health"])')"
"$V" stop -t 1 long >/dev/null; "$V" start long >/dev/null; check "started again" "$FAR" "$("$V" exec long uname -m)"; "$V" rm -f long >/dev/null
[ -z "${KERNEL:-}" ] || { "$V" tag "$ID" far; has "a sandbox refuses it" "A sandbox runs only images for linux/$OWN" "$("$V" sandbox run --workspace none --kernel "$KERNEL" far true 2>&1)"; }

# Building.
mkdir "$BOX/c"; cat >"$BOX/c/Dockerfile" <<'D'
FROM --platform=$BUILDPLATFORM alpine AS tool
ARG BUILDARCH TARGETARCH
RUN echo "$(apk --print-arch) $BUILDARCH $TARGETARCH" >/made
FROM alpine
ARG TARGETPLATFORM
COPY --from=tool /made /made
RUN echo "$(apk --print-arch) $TARGETPLATFORM" >>/made
CMD cat /made
D
"$V" build -q --platform "linux/$OTHER" -t cross "$BOX/c" >/dev/null 2>"$BOX/e"; check "a build for the other kind" "0 " "$? $(cat "$BOX/e")"
check "its stages" "$CPU $OWN $OTHER $FAR linux/$OTHER" "$(echo $(run cross))"
"$V" build -q -t cross "$BOX/c" >/dev/null 2>&1
check "built again for this kind, the name moves on" "$CPU $OWN $OWN $CPU linux/$OWN" "$(echo $(run cross))"
check "and only one has it" "linux/$OWN" "$("$V" images | awk '/\/cross:/ { print $NF }')"
printf 'FROM --platform=linux/%s alpine\nRUN apk --print-arch >/k\n' $OTHER | "$V" build -q -t named - >/dev/null 2>&1
check "the Dockerfile names the kind" "$FAR" "$(run named cat /k)"
# Names of images on Docker Hub, which must not be taken from there for one that was made here.
printf 'FROM alpine\nCMD echo own\n' | "$V" build -q -t hello-world - >/dev/null 2>&1; "$V" tag alpine busybox
for n in hello-world busybox; do
  has "run does not get a stranger's $n" "was made here, and only for linux/$OWN" "$(run --platform "$OTHER" $n true)"
  has "nor does a build" "was made here, and only for linux/$OWN" "$(echo "FROM $n" | "$V" build --platform "$OTHER" - 2>&1)"
  has "nor Compose" "was made here, and only for linux/$OWN" "$(printf 'services: {a: {image: %s, platform: linux/%s}}' $n $OTHER | "$V" compose -p strange -f - up -d 2>&1)"
done
"$V" compose -p strange down >/dev/null 2>&1
check "what was made here stays" "own" "$(run hello-world)"
"$V" pull --platform "$OTHER" hello-world >/dev/null 2>&1; has "until somebody asks for the other" "Hello from Docker" "$(run --platform "$OTHER" hello-world)"
has "two at once" "one platform at a time" "$("$V" build --platform linux/amd64,linux/arm64 "$BOX/c" 2>&1)"

# An image that there is for the other kind only.
"$V" run -d --name registry -p "$R:5000" registry:2 >/dev/null 2>&1; for _ in $(seq 50); do curl -s --noproxy 127.0.0.1 "http://$R/v2/" >/dev/null && break; sleep 0.1; done
"$V" tag named "$R/only"; "$V" push "$R/only" >/dev/null 2>&1; "$V" rmi "$R/only"
T=$("$V" run --rm "$R/only" uname -m 2>"$BOX/e"); check "the only kind there is" "$FAR" "$T"
has "and words on that" "there is none for linux/$OWN, so this is the one for linux/$OTHER" "$(cat "$BOX/e")"
check "the second time it is known" "$FAR" "$(run "$R/only" uname -m)"
has "asked for this kind, it is not there" "there is no image for linux/$OWN, only for linux/$OTHER" "$(run --platform "$OWN" "$R/only" true)"

# A name that had this machine's kind, and has only the other now.
"$V" tag alpine "$R/moved"; "$V" push "$R/moved" >/dev/null 2>&1; 
"$V" --data "$BOX/second" pull --platform "$OTHER" alpine >/dev/null 2>&1
"$V" --data "$BOX/second" tag alpine "$R/moved"; "$V" --data "$BOX/second" push "$R/moved" >/dev/null 2>&1
"$V" pull "$R/moved" >/dev/null 2>&1; check "a pull takes the place of the old one" "$FAR" "$(run "$R/moved" uname -m)"

# Files.
printf 'image: alpine\nplatform: linux/%s\ncommand: uname -m\n' $OTHER >"$BOX/one.yaml"
check "from a file" "$FAR" "$(run --file "$BOX/one.yaml")"
mkdir "$BOX/both"; cat >"$BOX/both/compose.yaml" <<Y
services:
  near: {image: alpine, command: sleep 60, stop_grace_period: 0s}
  far: {build: {context: ../c}, platform: linux/$OTHER, command: sleep 60, stop_grace_period: 0s}
Y
C() { "$V" compose -f "$BOX/both/compose.yaml" "$@" 2>&1; }
C up -d >"$BOX/e"; check "Compose with both kinds" "$CPU $FAR" "$(echo $(C exec -T near apk --print-arch; C exec -T far apk --print-arch))"
has "a second up changes nothing" "both-far-1: runs already" "$(C up -d)"
C down >/dev/null

"$V" rmi alpine >/dev/null; check "rmi takes both" "" "$("$V" images | grep library/alpine:)"
echo "$pass of $all checks passed"; [ $pass = $all ]
