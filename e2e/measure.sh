mkdir -p /tmp/o; ln -sf $(realpath out/bloodman) /tmp/o/bloodman-runc; runc --version; docker --version
dockerd --data-root /tmp/o/data --exec-root /tmp/o/exec -H unix:///tmp/o/s -p /tmp/o/pid --bip 172.31.78.1/24 --exec-opt native.cgroupdriver=systemd --add-runtime bloodman=/tmp/o/bloodman-runc >/tmp/o/log 2>&1 &
d() { docker -H unix:///tmp/o/s "$@"; }; for i in $(seq 300); do d info >/dev/null 2>&1 && break; sleep .3; done; d pull -q alpine
end=$((SECONDS + 240)); n=0; : >/tmp/res; cd /tmp
while [ $SECONDS -lt $end ]; do n=$((n+1)); for R in runc bloodman; do case $1 in
 kill) d run --name x$R$n --runtime $R -m 16m --memory-swap 16m alpine tail /dev/zero >/dev/null 2>&1; echo "$R $? oom=$(d inspect -f '{{.State.OOMKilled}}' x$R$n)" >>/tmp/res; d rm x$R$n >/dev/null;;
 pipe) o=$(d run --rm --runtime $R -m 16m alpine sh -c '(head -c 64m /dev/zero | tail | wc -c) 2>/dev/null; echo done' 2>&1; echo "code $?"); echo "$R $(echo $o)" >>/tmp/res;;
 echo) o=$(d run --rm --runtime $R -m 16m alpine sh -c 'echo done' 2>&1; echo "code $?"); echo "$R $(echo $o)" >>/tmp/res;;
esac; done; done; sort /tmp/res | uniq -c
dmesg | grep -i "killed process" | sed 's/.*(\(.*\)).*/\1/' | sort | uniq -c; grep -v "level=info" /tmp/o/log | sed 's/[0-9a-f]\{64\}/ID/g; s/time="[^"]*"//' | sort | uniq -c | sort -rn | head -12
