#!/bin/bash
# Works with sandboxes as an agent does, over the Model Context Protocol, and tries to get past its limits.
# usage: [KERNEL=FILE] e2e/agent.sh out/bloodman    (as root; the build has to be a static one)
V=$(realpath "$1"); HERE=$(dirname "$(realpath "$0")")
BOX=$(mktemp -d /tmp/bloodman-agent.XXXX); chmod 755 "$BOX"; mkdir "$BOX/work" "$BOX/root"; chown 1000:1000 "$BOX/work"
export BLOODMAN_DATA=$BOX/data
"$V" pull alpine >/dev/null 2>&1 || { echo "cannot pull alpine"; exit 1; }
python3 "$HERE/agent.py" "$V" "$BOX"; code=$?
"$V" ps -a -q | xargs -r "$V" rm -f >/dev/null
[ $code = 0 ] && rm -r "$BOX"
exit $code
