#!/bin/sh
# Installs Bloodman from its GitHub releases, after checking the download's SHA-256.
#   curl -fsSL https://github.com/juanpalopez/bloodman/releases/latest/download/install.sh | sh
# For agent sandboxes too, end it with: | sh -s -- --sandboxes
# On Linux it also installs the missing tools that Bloodman calls, with the system's package manager, and
# on Ubuntu an AppArmor profile, without which Bloodman can't run as a normal user there.
# On a Mac it hands over to Homebrew, which brings QEMU along.
#   BLOODMAN_VERSION      version to install, such as 0.1.0 (default: the latest release)
#   BLOODMAN_INSTALL_DIR  where to put the program (default: /usr/local/bin)
#   BLOODMAN_BASE_URL     where to download from instead, such as a mirror
set -eu

say() { printf '%s\n' "$*"; }
die() { printf 'bloodman-install: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

usage() {
  say "usage: install.sh [--sandboxes] [--no-packages]"
  say "  --sandboxes    also install what agent sandboxes need (QEMU and e2fsprogs)"
  say "  --no-packages  install only Bloodman, and name what is missing"
}

sha256_of() {
  if have sha256sum; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1
}

# Runs a command as root. It gets no input, because ours is this script; sudo asks on the terminal.
as_root() {
  if [ "$(id -u)" -eq 0 ]; then "$@" </dev/null; return; fi
  have sudo || die "this needs root, and there is no sudo here; run the installer as root"
  sudo "$@" </dev/null
}

on_mac() {
  [ "$machine" = arm64 ] || die "there is no build for Intel Macs, only for Apple silicon"
  have brew || die "on a Mac, Bloodman is installed with Homebrew; get it from https://brew.sh and run this again"
  [ -z "${BLOODMAN_VERSION:-}${BLOODMAN_INSTALL_DIR:-}${BLOODMAN_BASE_URL:-}" ] ||
    die "BLOODMAN_ settings have no effect on a Mac, where Homebrew installs the latest version"
  say "Running: brew install juanpalopez/tap/bloodman"
  brew install juanpalopez/tap/bloodman </dev/null
  say "Try it: bloodman run --rm alpine echo hello"
}

# Sets `missing` to the tools that are not there, and `lacking` to those that only running without root
# needs. Root's PATH has the sbin folders, yours may not.
find_missing() {
  missing=
  lacking=
  tools="curl ip iptables"
  # Some distributions compress the kernel's modules with xz, which Bloodman leaves to xz itself.
  [ "$sandboxes" = no ] || tools="$tools qemu-system-$machine qemu-img mkfs.ext4 xz"
  for tool in $tools; do
    (
      PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
      command -v "$tool" >/dev/null 2>&1 || exit 1
      # Alpine has an ip from BusyBox, which can't connect a container.
      [ "$tool" != ip ] || ip -V 2>&1 | grep -q iproute2
    ) || missing="$missing $tool"
  done
  [ "$person" != root ] || return 0
  for tool in newuidmap newgidmap pasta; do
    have "$tool" || lacking="$lacking $tool"
  done
}

# Whether there is a kernel that Bloodman finds: one with its modules, under the names it looks for.
have_kernel() {
  for kernel in /boot/vmlinu[xz]-*; do
    [ ! -e "/lib/modules/${kernel#/boot/vmlinu?-}/modules.dep" ] || return 0
  done
  for kernel in /lib/modules/*/vmlinuz; do
    [ ! -e "$kernel" ] || [ ! -e "${kernel%vmlinuz}modules.dep" ] || return 0
  done
  return 1
}

# The package that has tool $2, for package manager $1.
package_of() {
  case "$1:$2" in
    dnf:ip) echo iproute ;;
    dnf:iptables) echo iptables-nft ;;
    *:ip) echo iproute2 ;;
    *:mkfs.ext4) echo e2fsprogs ;;
    *:pasta) echo passt ;;
    apt-get:new?idmap) echo uidmap ;;
    dnf:new?idmap) echo shadow-utils ;;
    apk:new?idmap) echo shadow-subids ;;
    *:new?idmap) echo shadow ;;
    apt-get:qemu-img) echo qemu-utils ;;
    apt-get:xz) echo xz-utils ;;
    zypper:qemu-img) echo qemu-tools ;;
    apt-get:qemu-system-aarch64) echo qemu-system-arm ;;
    zypper:qemu-system-x86_64) echo qemu-x86 ;;
    zypper:qemu-system-aarch64) echo qemu-arm ;;
    dnf:qemu-system-x86_64 | apt-get:qemu-system-x86_64 | pacman:qemu-system-x86_64) echo qemu-system-x86 ;;
    *) echo "$2" ;;
  esac
}

# Installs packages with the package manager.
add_packages() {
  say "Installing with $manager: $*"
  case "$manager" in
    apt-get) as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" ;;
    dnf) as_root dnf install -y "$@" ;;
    pacman) as_root pacman -S --needed --noconfirm "$@" ;;
    zypper) as_root zypper --non-interactive install "$@" ;;
    apk) as_root apk add "$@" ;;
  esac
}

install_packages() {
  find_missing
  [ -n "$missing$lacking" ] || return 0
  manager=
  for candidate in apt-get dnf pacman zypper apk; do
    if have "$candidate"; then manager=$candidate; break; fi
  done
  if [ "$packages" = no ] || [ -z "$manager" ]; then
    [ -z "$missing" ] || say "Bloodman needs these tools, which are missing:$missing"
    return 0
  fi
  [ "$manager" != apt-get ] || (as_root apt-get update -qq) || say "apt-get could not get new package lists"
  wanted=
  for tool in $missing; do wanted="$wanted $(package_of "$manager" "$tool")"; done
  # shellcheck disable=SC2086  # a list of package names
  [ -z "$wanted" ] || add_packages $wanted ||
    die "$manager could not install:$wanted. Bloodman was not installed. Install the tools yourself, or use --no-packages"
  # One by one, because Bloodman works with sudo where a system does not have them.
  for tool in $lacking; do
    have "$tool" || (add_packages "$(package_of "$manager" "$tool")") || say "$manager did not install $tool"
  done
}

# Whether only root can change the program: it and every folder above it are root's.
only_root_changes_it() {
  place=$dir/bloodman
  while :; do
    [ -n "$(find "$place" -maxdepth 0 -user 0 ! -perm /022)" ] || return 1
    [ "$place" != / ] || return 0
    place=$(dirname "$place")
  done
}

# Ubuntu lets only programs with a profile make user namespaces, which running without root needs. Sets
# `obstacle` if that does not work out.
allow_namespaces() {
  [ "$(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null)" = 1 ] || return 0
  profile=/etc/apparmor.d/bloodman
  if [ "$packages" = no ]; then
    grep -qF "profile bloodman $dir/bloodman " "$profile" 2>/dev/null ||
      obstacle="--no-packages also leaves out the AppArmor profile"
    return 0
  fi
  # Otherwise any program could take its place, and with it the right that Ubuntu withholds.
  only_root_changes_it || { obstacle="others than root can change $dir/bloodman, so it gets no AppArmor profile"; return 0; }
  case "$dir" in
    *[!0-9A-Za-z/._-]*) obstacle="the AppArmor profile can't name the folder $dir"; return 0 ;;
  esac
  # For this one path, because nothing was checked about others.
  sed "s|^profile bloodman [^ ]*|profile bloodman $dir/bloodman|" "$work/$name/apparmor-profile" > "$work/profile"
  if [ -e "$profile" ] && ! cmp -s "$work/profile" "$profile"; then
    # AppArmor passes over files that end in ~.
    say "Keeping your old AppArmor profile as $profile~"
    (as_root cp "$profile" "$profile~") || { obstacle="the old AppArmor profile could not be kept"; return 0; }
  fi
  say "Adding the AppArmor profile $profile"
  # Read it once without loading it, so that no broken file gets in.
  (as_root apparmor_parser -Q -K "$work/profile" && as_root install -m 644 "$work/profile" "$profile" && as_root apparmor_parser -r "$profile") ||
    obstacle="the AppArmor profile could not be added"
}

# Sets `obstacle` to what keeps Bloodman from running without root, or to nothing.
find_obstacle() {
  obstacle=
  if [ "$person" = root ]; then obstacle="you are root"; return; fi
  # Two switches that turn namespaces off for users, the first on Debian and Arch Linux.
  for file in /proc/sys/kernel/unprivileged_userns_clone /proc/sys/user/max_user_namespaces; do
    [ "$(cat "$file" 2>/dev/null)" != 0 ] || { obstacle="$file is 0"; return; }
  done
  allow_namespaces
  [ -z "$obstacle" ] || return 0
  find_missing
  if [ -n "$lacking" ]; then obstacle="these tools are missing:$lacking"; return; fi
  for file in /etc/subuid /etc/subgid; do
    awk -F: -v name="$person" -v id="$(id -u "$person")" '$1 == name || $1 == id { found = 1 } END { exit !found }' "$file" 2>/dev/null ||
      { obstacle="$file has no line for $person"; return; }
  done
}

on_linux() {
  case "$machine" in x86_64 | aarch64) ;; *) die "there is no build for $machine, only for x86_64 and aarch64" ;; esac
  case "$machine" in aarch64) name=bloodman-linux-arm64 ;; *) name=bloodman-linux-x86_64 ;; esac
  releases=https://github.com/juanpalopez/bloodman/releases
  version=${BLOODMAN_VERSION:-}
  version=${version#v}
  case "$version" in
    "") base=$releases/latest/download ;;
    *[!0-9A-Za-z.-]*) die "'$version' is not a version" ;;
    *) base=$releases/download/v$version ;;
  esac
  base=${BLOODMAN_BASE_URL:-$base}
  dir=${BLOODMAN_INSTALL_DIR:-/usr/local/bin}
  case "$dir" in /*) ;; *) die "BLOODMAN_INSTALL_DIR has to start with /, and '$dir' does not" ;; esac
  [ ! -d "$dir/bloodman" ] || die "$dir/bloodman is a directory"

  page=https://github.com/juanpalopez/bloodman/blob/main/docs/install.md
  # Whoever will use Bloodman, also where they started this script with sudo.
  person=${SUDO_USER:-$(id -un)}

  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  # Never over plain HTTP, not even after a redirect. A mirror of your own may be anything, such as file://.
  protocols='=https'
  [ -z "${BLOODMAN_BASE_URL:-}" ] || protocols='=https,http,file'
  say "Downloading $name"
  for file in SHA256SUMS "$name.tar.gz"; do
    curl -fsSL --proto "$protocols" --proto-redir =https --retry 3 -o "$work/$file" "$base/$file" || die "could not download $base/$file"
  done
  expected=$(awk -v file="$name.tar.gz" '$2 == file { print $1 }' "$work/SHA256SUMS")
  [ "${#expected}" -eq 64 ] || die "SHA256SUMS has no single entry for $name.tar.gz"
  actual=$(sha256_of "$work/$name.tar.gz")
  [ "$actual" = "$expected" ] || die "the SHA-256 of $name.tar.gz is $actual, expected $expected; nothing was installed"
  tar -xzf "$work/$name.tar.gz" -C "$work" "$name/bloodman" "$name/apparmor-profile"

  install_packages

  # Copy beside the old program and rename, so that there is a whole program at every moment.
  mkdir -p "$dir" 2>/dev/null || :
  if [ -d "$dir" ] && [ -w "$dir" ]; then root=; else root=as_root; fi
  $root mkdir -p "$dir"
  dir=$(cd -P "$dir" && pwd -P) || die "$dir cannot be opened"
  $root install -m 755 "$work/$name/bloodman" "$dir/.bloodman.new"
  # Run it before replacing anything, so an unsupported machine keeps the version it has.
  installed=$("$dir/.bloodman.new" --version) || {
    $root rm -f "$dir/.bloodman.new"
    die "the program does not run on this machine; Bloodman was not installed"
  }
  $root mv -f "$dir/.bloodman.new" "$dir/bloodman"

  say "Installed $installed to $dir/bloodman"
  find_obstacle
  sudo=
  program=bloodman
  if [ -z "$obstacle" ] || [ "$person" = root ]; then
    found=$(command -v bloodman) || found=
  else
    sudo="sudo "
    say "Without root it does not run yet, because $obstacle. See $page#without-root"
    # Some systems leave /usr/local/bin out of the PATH that sudo uses.
    found=$(as_root sh -c 'command -v bloodman' 2>/dev/null) || found=
  fi
  [ "$found" = "$dir/bloodman" ] || program=$dir/bloodman
  say "Try it: $sudo$program run --rm alpine echo hello"
  if [ "$sandboxes" = yes ]; then
    have_kernel || say "Sandboxes also need a Linux kernel with its modules, and Bloodman finds none here; see $page#a-kernel-for-sandboxes"
    [ -n "$obstacle" ] || say "For sandboxes without sudo, see $page#sandboxes-without-root"
  fi
}

# Everything runs from main, called on the last line, so a cut-off download does nothing.
main() {
  sandboxes=no
  packages=yes
  for arg in "$@"; do
    case "$arg" in
      --sandboxes) sandboxes=yes ;;
      --no-packages) packages=no ;;
      -h | --help) usage; exit 0 ;;
      *) usage >&2; die "unknown option '$arg'" ;;
    esac
  done
  machine=$(uname -m)
  case "$(uname -s)" in
    Linux) on_linux ;;
    Darwin) on_mac ;;
    *) die "Bloodman runs on Linux and macOS only" ;;
  esac
}

main "$@"
