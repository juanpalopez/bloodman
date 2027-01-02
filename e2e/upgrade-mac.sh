#!/bin/bash
# Upgrades a Mac's Bloodman with a brew and a curl of our own, so it needs no virtual machine and changes nothing.
# usage: e2e/upgrade-mac.sh out/bloodman
set -u
T=$(cd "$(mktemp -d /tmp/bloodman-upgrade.XXXX)" && pwd -P); cellar=$T/brew/Cellar/bloodman
old=$("$1" --version | awk '{ print $3 }'); new=9${old#?}
pass=0; all=0
check() { # name, what it should be, what it is
  all=$((all + 1))
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"; else echo "FAIL  $1"; echo "  want: $2"; echo "  got:  $3"; fi
}
mkdir -p "$T/tools" "$T/brew/bin" "$cellar/$old/bin" "$cellar/$new/bin"
cp "$1" "$cellar/$old/bin/bloodman"; cp "$1" "$T/own"
printf '#!/bin/sh\necho "bloodman version %s"\n' "$new" > "$cellar/$new/bin/bloodman"
printf '#!/bin/sh\nprintf https://github.com/juanpalopez/bloodman/releases/tag/v%s\n' "$new" > "$T/tools/curl"
cat > "$T/brew/bin/brew" <<BREW
#!/bin/sh
echo "\$*" >> "$T/asked"
[ "\$1" != upgrade ] || [ -e "$T/late" ] || ln -sf "$cellar/$new/bin/bloodman" "$T/brew/bin/bloodman"
BREW
chmod +x "$T/tools/curl" "$T/brew/bin/brew" "$cellar/$new/bin/bloodman"
ln -s "$cellar/$old/bin/bloodman" "$T/brew/bin/bloodman"
export PATH=$T/tools:$PATH; V=$T/brew/bin/bloodman

check "--check" "bloodman $new is out, and this is $old; get it with: bloodman upgrade" "$("$V" upgrade --check)"
check "one that Homebrew did not install" yes "$("$T/own" --json upgrade 2>&1 | grep -q '"error":"not_upgradable"' && echo yes)"
check "nothing was asked of Homebrew" no "$([ -e "$T/asked" ] && echo yes || echo no)"
touch "$T/late"
check "before Homebrew has it" yes "$("$V" --json upgrade 2>&1 | grep -q '"error":"upgrade_failed".*Homebrew' && echo yes)"
rm "$T/late" "$T/asked"
check "upgrade" "bloodman is now $new" "$("$V" upgrade 2>/dev/null)"
check "what Homebrew was asked" "update upgrade juanpalopez/tap/bloodman" "$(echo $(cat "$T/asked"))"
echo; echo "$pass of $all passed"
rm -rf "$T"
[ "$pass" = "$all" ]
