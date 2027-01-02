#!/bin/bash
# Starts a real sandbox and checks what it can and cannot reach.
# usage: [KERNEL=FILE] e2e/sandbox.sh out/bloodman    (as root, or as a user with numbers in /etc/subuid; the build has to be a static one)
V=$(realpath "$1"); HERE=$(dirname "$(realpath "$0")")
BOX=$(mktemp -d /tmp/bloodman-sandbox.XXXX); chmod 755 "$BOX"
export BLOODMAN_DATA=$BOX/data
pass=0; all=0
# As root, the project belongs to somebody else. A user has only their own.
OWNER=1000; [ "$(id -u)" = 0 ] || OWNER=$(id -u)
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  ${3:0:600}"; fi
}
in_box() { timeout 20 "$V" exec box "$@"; }

# A server on this machine, and curl told to find api.example.com there.
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=api.example.com -addext subjectAltName=DNS:api.example.com -keyout "$BOX/key" -out "$BOX/cert" 2>/dev/null
python3 "$HERE/server.py" 18090 18443 "$BOX/cert" "$BOX/key" & SERVER=$!
trap 'kill $SERVER' EXIT
mkdir "$BOX/home" "$BOX/work" "$BOX/other"; echo secret >"$BOX/other/file"; echo from-outside >"$BOX/work/note"; chown $OWNER:$OWNER "$BOX/work"
printf 'connect-to = "::127.0.0.1:18443"\ncacert = "%s"\nnoproxy = "*"\n' "$BOX/cert" >"$BOX/home/.curlrc"
ip=$(hostname -I | tr ' ' '\n' | grep -m1 '^[0-9.]*$')

"$V" pull alpine >/dev/null 2>&1 || { echo "cannot pull alpine"; exit 1; }
env -u HTTPS_PROXY -u https_proxy KEY_FOR_TEST=the-real-key HOME=$BOX/home "$V" sandbox run -d --name box --workspace "$BOX/work" --allow "$ip:18090" \
  --key "mine=api.example.com,x-api-key,KEY_FOR_TEST" ${KERNEL:+--kernel "$KERNEL"} --memory 1g --cpus 2 alpine >/dev/null || exit 1

check "a kernel of its own" "yes" "$([ "$(in_box cat /proc/sys/kernel/random/boot_id)" != "$(cat /proc/sys/kernel/random/boot_id)" ] && echo yes)"
check "shared directory" "from-outside" "$(in_box cat "$BOX/work/note")"
check "starts in the shared directory" "$BOX/work" "$(in_box pwd)"
in_box sh -c 'echo made-inside >made'
check "files come out as the owner's" "made-inside $OWNER" "$(cat "$BOX/work/made") $(stat -c %u "$BOX/work/made")"
check "nothing else of the machine shows" "no" "$(in_box sh -c "cat $BOX/other/file 2>/dev/null || echo no")"
check "exit code and both streams" "out 5 err" "$(echo $(in_box sh -c 'echo out; echo err >&2; exit 5' 2>"$BOX/err"; echo "$? $(cat "$BOX/err")"))"
head -c 8000000 /dev/urandom >"$BOX/big"
check "8 MB through and back" "$(sha256sum <"$BOX/big")" "$(timeout 20 "$V" exec -i box cat <"$BOX/big" | sha256sum)"
check "terminal" "/dev/pts/0 30 90" "$(timeout 20 script -qec "stty rows 30 cols 90; $V exec -it box sh -c 'sleep 1; echo \$(tty) \$(stty size)'" /dev/null </dev/null | tr -d '\r')"

get="wget -T 5 -qO-"
check "allowed host" "plain /a?b $ip:18090" "$(in_box $get "http://$ip:18090/a?b")"
check "allowed host through a tunnel" "plain /t x" "$(in_box sh -c "(printf 'CONNECT $ip:18090 HTTP/1.1\r\n\r\n'; sleep 1; printf 'GET /t HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n') | nc bloodman.internal 3128" | tail -1)"
check "other host refused" "403" "$(in_box $get http://example.com/ 2>&1 | grep -o 403)"
check "other port refused" "403" "$(in_box $get "http://$ip:18443/" 2>&1 | grep -o 403)"
check "no way around the proxy" "none none none" "$(in_box sh -c "for to in '$ip 18090' '10.0.2.2 18090' '10.0.2.2 22'; do nc -w 3 \$to </dev/null >/dev/null 2>&1 && echo open || echo none; done" | tr '\n' ' ' | sed 's/ $//')"
check "no name service" "none" "$(in_box sh -c 'timeout 5 nslookup example.com 10.0.2.3 >/dev/null 2>&1 && echo open || echo none')"
"$V" sandbox allow box example.net
check "allowed later" "allow" "$(in_box $get http://example.net/ >/dev/null 2>&1; "$V" sandbox log box | awk '/example.net/ { print $2 }')"
check "log of what was refused" "deny" "$("$V" sandbox log box | awk '/example.com:80/ { print $2 }')"

answer=$(in_box sh -c "$get -Y off --header 'x-api-key: wrong' --post-data hello \$MINE_BASE_URL/v1/messages")
check "key added outside" '{"path": "/v1/messages", "key": "the-real-key", "host": "api.example.com", "sent": "hello"} last' "$(echo $answer)"
refused=$(in_box sh -c "(printf 'TRACE /mine/x HTTP/1.1\r\nHost: x\r\n\r\n'; sleep 1) | nc bloodman.internal 3128" | head -1 | tr -d '\r')
check "no request that is sent back with the key" "HTTP/1.1 405 Method Not Allowed" "$refused"
in_box sh -c 'cp /bin/busybox tool; chmod 755 tool; chmod 4755 tool; chmod 2755 tool' 2>/dev/null
check "no setuid files in the shared directory" "755" "$(stat -c %a "$BOX/work/tool")"
check "key not inside" "0" "$(in_box sh -c 'cat /proc/*/environ /proc/*/cmdline /facts.json 2>/dev/null | grep -c "the-real-[k]ey"')"
check "key not on the disk here" "" "$(grep -rl the-real-key "$BLOODMAN_DATA/containers" 2>/dev/null)"

qemu=$(pgrep -P "$("$V" inspect box | sed -n 's/.*"keeper": \([0-9]*\).*/\1/p')" qemu)
check "QEMU is confined" "CapEff: 0000000000000000 NoNewPrivs: 1 Seccomp: 2 uid $OWNER net lo" "$(echo $(grep -E 'CapEff|NoNewPrivs|Seccomp:' /proc/$qemu/status) uid $(stat -c %u /proc/$qemu) net $(nsenter -t $qemu $([ "$OWNER" = 1000 ] || echo -U --preserve-credentials) -n ip -o link | cut -d: -f2 | tr -d " " | tr "\n" " " | sed "s/ $//"))"

"$V" exec box sleep 4321 & cli=$!; sleep 1; kill -9 $cli; wait $cli 2>/dev/null; sleep 1
check "a command ends with its caller" "0" "$(in_box sh -c 'ps | grep -c "[s]leep 4321"')"

# A container inside the sandbox, where the kernel has cgroup v2.
in_box sh -c 'mkdir -p /b/rootfs/bin && cp /bin/busybox /b/rootfs/bin/ && cp -r /lib /b/rootfs/ && cd /b && bloodman oci spec &&
  sed -i "s/\"terminal\": true/\"terminal\": false/; s#\"sh\"#\"/bin/busybox\", \"sh\", \"-c\", \"echo \$\$; busybox cat /sys/fs/cgroup/pids.max; busybox mknod /dev/shm/k c 1 11 2>/dev/null; busybox head -c1 /dev/shm/k 2>\&1 | busybox tail -c 24\"#; s#\"pids\": {[^}]*}#\"pids\": {\"limit\": 77}#" config.json'
check "a container in the sandbox" "1" "$(in_box bloodman oci run -b /b inner 2>&1 | head -1)"

# After this machine slept, the sandbox's clock is behind in the same way.
in_box date -s @1700000000 >/dev/null; sleep 7
apart=$(($(in_box date +%s) - $(date +%s)))
check "the clock is put right" "yes" "$([ "${apart#-}" -le 2 ] && echo yes || echo "$apart seconds apart")"

in_box sh -c 'echo kept >/root/file'
check "stop" "box" "$("$V" stop box)"
check "start needs the key again" "1" "$("$V" start box >/dev/null 2>&1; echo $?)"
KEY_FOR_TEST=x "$V" start box >/dev/null
check "files are kept" "kept" "$(in_box cat /root/file)"
check "remove" "box 0 0" "$("$V" rm -f box) $([ -d "/proc/$qemu" ] && echo 1 || echo 0) $(ls "$BLOODMAN_DATA/containers" | wc -l)"

# An agent that tries to leave commands behind for whoever uses Git in the project next.
W=$BOX/repo; G="git -c user.name=a -c user.email=a@b.c"
mkdir -p "$W/sub" "$W/.husky"; (cd "$W/sub" && git init -q . && echo s >s && git add s && $G commit -qm s)
(cd "$W" && git init -q -b main . && echo one >file && git add file .husky 2>/dev/null && git -c protocol.file.allow=always submodule --quiet add ./sub sub 2>/dev/null; git add -A 2>/dev/null; $G commit -qm one; git config core.hooksPath .husky)
chown -R $OWNER:$OWNER "$W"
state() { (cd "$W"; find .git sub/.git .husky -type f ! -name index | sort | xargs sha256sum | sha256sum); }
before=$(state)
"$V" sandbox run -d --name repo --workspace "$W" ${KERNEL:+--kernel "$KERNEL"} --memory 1g alpine/git >/dev/null
at_repo() { timeout 20 "$V" exec repo "$@"; }
at_repo sh -c "echo two >>file; $G commit -qam two" >/dev/null 2>&1
# A caller that hangs up right after its request, as happens while a sandbox starts on a busy machine.
[ "$(id -u)" != 0 ] || check "a request left behind does not swallow the next one" "fine fine fine fine fine fine" "$(python3 -I - "$V" "$BLOODMAN_DATA" <<'P' 2>&1
import glob, json, os, socket, struct, subprocess, sys
program, data = sys.argv[1:]
os.chdir(os.path.dirname(glob.glob(data + "/**/run/line0", recursive=True)[0]))
said = []
for i in range(6):
    line = socket.socket(socket.AF_UNIX); line.connect("line0")
    request = json.dumps({"nonce": "%064d" % i, "args": ["sleep", "0.5"], "env": ["PATH=/bin"], "cwd": "/", "user": "", "tty": False, "patient": i % 2 == 0}).encode()
    line.send(b"R" + struct.pack("<I", len(request)) + request); line.close()
    try: said.append(subprocess.run([program, "exec", "repo", "echo", "fine"], capture_output=True, text=True, timeout=30).stdout.strip())
    except subprocess.TimeoutExpired: said.append("hangs")
print(*said)
P
)"
timeout 2 "$V" exec -i repo sleep 300 </dev/zero >/dev/null 2>&1
check "nor does input that nobody took" "fine 0" "$(timeout 30 "$V" exec repo echo fine) $(at_repo sh -c 'ps | grep -c "[s]leep 300"')"
check "much input goes through" "$(head -c 20000000 /dev/zero | cksum)" "$(head -c 20000000 /dev/zero | timeout 60 "$V" exec -i repo sh -c 'sleep 1; cksum')"
check "commands with much input, one after the other" "4 x" "$(for _ in 1 2 3 4; do head -c 3000000 /dev/zero | timeout 30 "$V" exec -i repo head -c 9 | wc -c; echo said | timeout 30 "$V" exec -i repo cat; done | sort | uniq -c | awk '{print $1, $2}' | xargs | sed 's/^4 9 4 said$/4 x/')"
check "output at the very end" "300000" "$(head -c 3000000 /dev/zero | timeout 30 "$V" exec -i repo sh -c 'head -c 300000 /dev/zero' | wc -c)"
check "Git works in the sandbox" "two one" "$(at_repo git log --format=%s 2>&1 | tr '\n' ' ' | sed 's/ $//')"
check "its commits come out as a bundle" "two" "$(at_repo git bundle create - main 2>/dev/null >"$BOX/b"; git clone -q -b main "$BOX/b" "$BOX/clone" 2>/dev/null; git -C "$BOX/clone" log -1 --format=%s)"
at_repo sh -c '
  umount .git sub/.git; umount -l .git sub/.git; evil="touch '"$W"'/RAN"
  for d in .git sub/.git; do
    git config -f $d/config core.fsmonitor "$evil"; printf "[core]\nfsmonitor = $evil\n" >>$d/config; echo "$evil" >$d/hooks/pre-commit; echo /tmp >$d/commondir
    mv $d $d.old; rm -rf $d; mkdir $d; ln -sf /tmp $d
  done
  echo "$evil" >.husky/pre-commit; mv .husky h2; mv sub sub2; rm -rf sub; mkdir sub2' >/dev/null 2>&1
check "nothing can be planted in Git's data" "$before" "$(state)"
check "git status runs nothing of the sandbox's" "no" "$(cd "$W"; git -c safe.directory='*' status >/dev/null 2>&1; [ -e RAN ] && echo yes || echo no)"
at_repo sh -c 'mkdir new; git init -q new' >/dev/null 2>&1
check "a new repository is reported" "1" "$("$V" stop repo 2>&1 | grep -c 'careful: the sandbox made .*/new/.git')"
"$V" start repo >/dev/null 2>&1
check "commits are kept after a stop" "two" "$(at_repo git log -1 --format=%s 2>&1)"
"$V" rm -f repo >/dev/null

# Git data under other names: a worktree layout around a bare repository, and a Git directory elsewhere.
L=$BOX/layout; mkdir -p "$L/apart"; git init -q --bare "$L/.bare"; echo 'gitdir: ./.bare' >"$L/.git"; git init -q --separate-git-dir="$L/meta" "$L/apart"
mkdir "$L/tree"; mkdir -p "$L/.bare/worktrees/tree"; echo "gitdir: $L/.bare/worktrees/tree" >"$L/tree/.git"; echo ../.. >"$L/.bare/worktrees/tree/commondir"; echo ref: refs/heads/t >"$L/.bare/worktrees/tree/HEAD"
chown -R $OWNER:$OWNER "$L"; before=$(cat "$L/.bare/config" "$L/meta/config" "$L/.git" "$L/apart/.git" | sha256sum)
"$V" sandbox run -d --name layout --workspace "$L" ${KERNEL:+--kernel "$KERNEL"} --memory 1g alpine/git >/dev/null
check "Git works there too" "inside" "$(timeout 20 "$V" exec -w "$L/apart" layout sh -c 'git config --global safe.directory "*"; git config user.name inside && git config user.name' 2>&1)"
timeout 20 "$V" exec layout sh -c '
  for d in .bare meta; do umount $d; echo "[core]" >>$d/config; mv $d $d.old; done; echo "gitdir: /tmp" >.git; echo "gitdir: /tmp" >apart/.git
  git init -q --bare fresh; mkdir -p trap/.git; mkfifo trap/.git/config' >/dev/null 2>&1
check "Git data is protected under any name" "$before" "$(cat "$L/.bare/config" "$L/meta/config" "$L/.git" "$L/apart/.git" | sha256sum)"
check "a new bare repository is reported, and a pipe stops nothing" "2 0" "$(timeout 30 "$V" stop layout 2>"$BOX/said" >/dev/null; code=$?; echo "$(grep -cE 'careful: the sandbox made .*/(fresh|trap/.git)\.' "$BOX/said") $code")"
"$V" rm -f layout >/dev/null
printf 'FROM alpine\nHEALTHCHECK --interval=100ms CMD uname -r\n' | "$V" build -q -t checked - >/dev/null 2>&1
id=$("$V" sandbox run -d --name checked --workspace none ${KERNEL:+--kernel "$KERNEL"} --memory 1g checked); sleep 1
check "health checks are for containers only" "running none " "$("$V" ps --json | python3 -I -c 'import json, sys; print(*[c["status"] + " " + (c.get("health") or "none") for c in json.load(sys.stdin) if c["name"] == "checked"])') $(ls "$BLOODMAN_DATA/containers/$id" | grep health)"
"$V" rm -f checked >/dev/null
# The file that says what a sandbox may do is in the directory that it shares.
mkdir -p "$BOX/conf/sub"; echo "image: alpine
x-bloodman: {workspace: .., allow: [example.com]}" >"$BOX/conf/sub/agent.yaml"
ln -s sub/agent.yaml "$BOX/conf/link.yaml"; chown -R $OWNER:$OWNER "$BOX/conf"; before=$(sha256sum <"$BOX/conf/sub/agent.yaml")
"$V" sandbox run -d --rm --name conf --share-git ${KERNEL:+--kernel "$KERNEL"} --memory 1g --file "$BOX/conf/sub/agent.yaml" >/dev/null
timeout 20 "$V" exec conf sh -c "cd $BOX/conf; echo x >new; echo '# more' >>sub/agent.yaml; mv new sub/agent.yaml; mv sub other; echo made >made" >/dev/null 2>&1
check "a sandbox cannot change the file that describes it" "$before made" "$(sha256sum <"$BOX/conf/sub/agent.yaml") $(cat "$BOX/conf/made")"
check "and a link that it could change is refused" "1" "$("$V" sandbox run -d --workspace "$BOX/conf" ${KERNEL:+--kernel "$KERNEL"} --file "$BOX/conf/link.yaml" 2>&1 | grep -c 'is a link in the shared directory')"
"$V" stop conf >/dev/null
echo; echo "$pass of $all passed"
[ "$pass" = "$all" ]
