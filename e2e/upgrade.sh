#!/bin/bash
# Upgrades Bloodman to a release made here, which a curl of our own hands out in place of GitHub.
# usage: e2e/upgrade.sh out/bloodman    (as root on Linux; with access to Docker Hub)
set -u
source=$(realpath "$1"); here=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d /tmp/bloodman-upgrade.XXXX); export BLOODMAN_DATA=$T/data; unset BLOODMAN_JSON
pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  $3"; fi
}
field() { python3 -Ic 'import json, sys; d = json.loads(sys.stdin.read().strip().split("\n")[-1]); print(eval(sys.argv[1]))' "$1"; }
case "$(uname -m)" in aarch64) name=bloodman-linux-arm64 ;; *) name=bloodman-linux-x86_64 ;; esac
old=$("$source" --version | awk '{ print $3 }')
new=9${old#?}   # As long as the old one, so that it can take its place in the program.

mkdir -p "$T/bin" "$T/tools" "$T/release" "$T/$name"
V=$T/bin/bloodman
cp "$source" "$V"; ln -s bloodman "$T/bin/bloodman-runc"
# release FILE: makes a release with that program
release() {
  cp "$1" "$T/$name/bloodman"; chmod +x "$T/$name/bloodman"; cp "$here/tools/apparmor-profile" "$T/$name/"
  tar -czf "$T/release/$name.tar.gz" -C "$T" "$name"; cp "$here/docs/install.sh" "$T/release/"
  (cd "$T/release" && sha256sum ./*.tar.gz install.sh | sed 's|\./||' > SHA256SUMS)
}
python3 -Ic 'import sys; a, b, old, new = sys.argv[1:]; p = open(a, "rb").read(); assert old.encode() in p; open(b, "wb").write(p.replace(old.encode(), new.encode()))' "$source" "$T/newer" "$old" "$new"
release "$T/newer"
real=$(command -v curl)
cat > "$T/tools/curl" <<CURL
#!/bin/bash
for url; do :; done
into=/dev/stdout; for i in "\$@"; do [ "\${last:-}" != -o ] || into=\$i; last=\$i; done
case "\$url" in
  */bloodman/releases/latest) [ ! -e "$T/offline" ] || { echo "curl: (6) Could not resolve host: github.com" >&2; exit 6; }
    printf 'https://github.com/juanpalopez/bloodman/releases/tag/v%s' "\$(cat "$T/latest")" ;;
  */bloodman/releases/download/v$new/*) cat "$T/release/\${url##*/}" > "\$into" ;;
  */bloodman/releases/*) echo "curl: (22) 404 for \$url" >&2; exit 22 ;;
  *) exec $real "\$@" ;;
esac
CURL
chmod +x "$T/tools/curl"; export PATH=$T/tools:$PATH
version() { "$V" --version | awk '{ print $3 }'; }
# refused PYTHON ARGS...: what the failure of an upgrade says
refused() { local what=$1; shift; "$V" --json upgrade "$@" 2>&1 >/dev/null </dev/null | field "$what"; }

echo "$old" > "$T/latest"
check "nothing newer" "bloodman $old is up to date" "$("$V" upgrade)"
echo 0.0.1 > "$T/latest"
check "never an older one" "bloodman $old is up to date" "$("$V" upgrade)"
echo "$new" > "$T/latest"
check "--check" "bloodman $new is out, and this is $old; get it with: bloodman upgrade" "$("$V" upgrade --check)"
check "--check as JSON" "('$old', '$new', False)" "$("$V" --json upgrade --check | field '(d["version"], d["latest"], d["upgraded"])')"
check "--check changes nothing" "$old" "$(version)"
check "a version as a word" bad_usage "$(refused 'd["error"]' "$new")"
touch "$T/offline"; check "without a network" download_failed "$(refused 'd["error"]')"; rm "$T/offline"
echo 'surprise' > "$T/latest"; check "an answer that is no version" download_failed "$(refused 'd["error"]')"; echo "$new" > "$T/latest"

echo "echo changed >&2" >> "$T/release/install.sh"
check "a changed install script" "('download_failed', True)" "$(refused '(d["error"], "install.sh" in d["message"])' --no-packages)"
release "$T/newer"; echo changed >> "$T/release/$name.tar.gz"
check "a changed program" upgrade_failed "$(refused 'd["error"]' --no-packages)"
printf '#!/bin/sh\nexit 1\n' > "$T/broken"; release "$T/broken"
check "a program that does not run here" upgrade_failed "$(refused 'd["error"]' --no-packages)"
release "$T/newer"
cp "$V" "$T/bin/other"
check "a program with another name" not_upgradable "$("$T/bin/other" --json upgrade 2>&1 >/dev/null | field 'd["error"]')"
check "the old one stays after all that" "$old bloodman bloodman-runc other" "$(version) $(echo $(ls -A "$T/bin"))"

"$V" run -d --name web --restart always -p 18097:80 alpine sh -c 'echo $$ > /pid; while :; do echo hello | nc -l -p 80; done' >/dev/null 2>&1
"$V" run -d --name again --restart always alpine sh -c 'echo started; sleep 2' >/dev/null 2>&1
# Settings of the install script, which must not lead it elsewhere.
check "upgrade" "('$new', '$new', True)" "$(BLOODMAN_INSTALL_DIR=$T/elsewhere BLOODMAN_VERSION=0.1.0 BLOODMAN_BASE_URL=file:///nothere "$V" --json upgrade --no-packages 2>"$T/said" | field '(d["version"], d["latest"], d["upgraded"])')"
check "the new one is there" "$new no" "$(version) $([ -e "$T/elsewhere" ] && echo yes || echo no)"
check "the link for Docker leads to it" "$new" "$("$T/bin/bloodman-runc" --version | awk 'NR == 1 { print $3 }')"
check "a container goes on" "running hello" "$("$V" --json ps | field '[r["status"] for r in d if r["name"] == "web"][0]') $(nc -w 2 127.0.0.1 18097 </dev/null || timeout 3 bash -c 'cat < /dev/tcp/127.0.0.1/18097')"
before=$("$V" logs again | grep -c started); sleep 6
check "the old keeper still restarts" yes "$([ "$("$V" logs again | grep -c started)" -gt "$before" ] && echo yes || echo no)"
check "exec and stop from the new one" "in 0" "$("$V" exec web echo in) $("$V" stop -t 0 web >/dev/null; echo $?)"
check "start with the new one" running "$("$V" --json start web | field 'd["status"]')"
check "then it is the newest" "bloodman $new is up to date" "$("$V" upgrade)"

for id in $("$V" ps -a -q); do "$V" rm -f "$id" >/dev/null; done
echo; echo "$pass of $all passed"
[ "$pass" = "$all" ] && rm -rf "$T" || cat "$T/said"
[ "$pass" = "$all" ]
