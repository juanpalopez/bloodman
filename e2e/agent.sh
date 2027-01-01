#!/bin/bash
# Works with sandboxes as an agent does, over the Model Context Protocol, and tries to get past its limits.
# usage: [KERNEL=FILE] bash e2e/agent.sh out/bloodman    (on Linux as root or as a user, with a static build; on a Mac as yourself)
V=$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1"); HERE=$(cd "$(dirname "$0")" && pwd -P)
BOX=$(cd "$(mktemp -d /tmp/bloodman-agent.XXXX)" && pwd -P); chmod 755 "$BOX"; mkdir "$BOX/work" "$BOX/root"
export BLOODMAN_DATA=$BOX/data
# Whoever used sudo to run this doesn't count: the tests say themselves who the person is.
unset SUDO_UID SUDO_GID
MAC=; [ "$(uname)" = Darwin ] && MAC=1
[ -n "$MAC" ] || [ "$(id -u)" != 0 ] || chown 1000:1000 "$BOX/work"
"$V" pull alpine >/dev/null 2>&1 || { echo "cannot pull alpine"; exit 1; }
python3 "$HERE/agent.py" "$V" "$BOX"; code=$?
for id in $("$V" ps -a -q); do "$V" rm -f "$id" >/dev/null; done
if [ -n "$MAC" ]; then "$V" machine stop; "$V" machine rm --force; fi
[ $code = 0 ] && rm -r "$BOX"
exit $code
