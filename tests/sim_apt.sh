#!/usr/bin/env bash
# Real apt, live Ubuntu + NVIDIA + Lambda repositories, pretend computers: does the driver step resolve, and does it keep
# the desktop? Nothing is installed and root is not needed (an empty apt root per case). About 8 minutes, 400 MB in /tmp.
# shellcheck disable=SC2034  # the installer reads these
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
W=$(mktemp -d /tmp/qsim.XXXXXX); trap 'rm -rf "$W"' EXIT
pass=0 fail=0
ok() { printf 'ok   %s\n' "$1"; pass=$((pass+1)); }; no() { printf 'FAIL %s\n' "$1"; fail=$((fail+1)); }
sed '$d' "$here/install-qore-dlkit.sh" > "$W/lib.sh"

newroot() {   # <root> <Ubuntu release>
  local r="$1" c=noble; [[ "$2" == 26.04 ]] && c=resolute; [[ "$2" == 22.04 ]] && c=jammy
  mkdir -p "$r"/{etc/apt/{apt.conf.d,preferences.d,sources.list.d,trusted.gpg.d},var/lib/{apt/lists/partial,dpkg},var/cache/apt/archives/partial}; : > "$r/var/lib/dpkg/status"
  for s in "$c" "$c-updates" "$c-security"; do echo "deb [trusted=yes arch=amd64] http://archive.ubuntu.com/ubuntu $s main restricted universe"; done > "$r/etc/apt/sources.list"
  echo "deb [trusted=yes arch=amd64] https://developer.download.nvidia.com/compute/cuda/repos/ubuntu${2//./}/x86_64/ /" > "$r/etc/apt/sources.list.d/cuda.list"
  cat > "$r/apt.conf" <<C
Dir "$r"; Dir::State::status "$r/var/lib/dpkg/status"; Dir::Etc::Parts "$r/etc/apt/apt.conf.d"; Debug::NoLocking "1"; APT::Architecture "amd64"; APT::Architectures {"amd64";}; Acquire::Languages "none"; APT::Sandbox::User "";
C
}
A() { APT_CONFIG="$R/apt.conf" "$@"; }
pretend() {   # add what apt would install for "$@" to the pretend computer
  local l; l=$(A apt-get -s --allow-downgrades install "$@" 2>&1) || { printf '%s\n' "$l" | tail -8; return 1; }
  printf '%s\n' "$l" | sed -nE 's/^Inst ([^ ]+) (\[[^]]*\] )?\(([^ ]+) .*/\1=\3/p' > "$R/l"
  (( $(wc -l < "$R/l") )) || return 1
  xargs -a "$R/l" env APT_CONFIG="$R/apt.conf" apt-cache show 2>/dev/null | awk '/^Package: /{print; print "Status: install ok installed"; next} /^(Filename|Size|SHA|MD5|Description)/{next} {print}' >> "$R/var/lib/dpkg/status"
  # An upgraded package: only the new version stays.
  awk -v RS= -v ORS='\n\n' '{n=$2} !(n in s) {o[++c]=n} {s[n]=$0} END {for (i=1; i<=c; i++) print s[o[i]]}' "$R/var/lib/dpkg/status" > "$R/st" && mv "$R/st" "$R/var/lib/dpkg/status"
}
step() {      # the installer's own driver step against the pretend computer; apt itself only simulates
  (
    set +u; source "$W/lib.sh"; set -u; set +e
    export APT_CONFIG="$R/apt.conf"; UBUNTU="$1"; gpu_ids() { echo "$GPU"; }; choose_versions; LOG=x; WORK="$R"; ROOT="$R/opt"; APT_DIR="$R/etc/apt"; LOAD_BLOCK="$R/block"; BACKUP="$R/backup"; mkdir -p "$ROOT"
    uname() { [[ "$1" == -r ]] && cat "$R/kernel"; }; newest_kernel() { cat "$R/kernel"; }; loaded_driver() { :; }; has_nvswitch() { return 1; }
    dpkg-query() { command dpkg-query --admindir="$R/var/lib/dpkg" "$@"; }
    modinfo() { echo "${DRIVER}.1"; }; has_desktop() { return 0; }; secure_boot_on() { return 1; }; dpkg() { :; }
    apt_get() {
      case " $* " in
        *" -s "*) command apt-get "$@" | tee "$R/sim"; return "${PIPESTATUS[0]}" ;;
        *" nvidia-driver-pinning-"*) (cd "$R" && command apt-get download "${!#}" >/dev/null 2>&1 && command dpkg-deb -x nvidia-driver-pinning-*.deb x && cp x/etc/apt/preferences.d/* "$APT_DIR/preferences.d/") ;;
        *" update "*) command apt-get update -qq >/dev/null 2>&1 ;;
      esac; }
    if [[ -n "${DEBUG:-}" ]]; then eval "$DEBUG"; fi
    install_driver
  )
}
for u in ${ONLY_UBUNTU:-22.04 24.04 26.04}; do
  B="$W/base-$u"; newroot "$B" "$u"; R="$B"; A apt-get update -qq 2>&1 | grep -v '^W' | head -5
  meta=linux-generic; [[ $u == 26.04 ]] || meta=linux-generic-hwe-$u
  pretend ubuntu-minimal ubuntu-desktop-minimal "$meta" openssh-server || { no "$u base"; continue; }
  sed -nE 's/^linux-image-([0-9][^=]*-generic)=.*/\1/p' "$R/l" | head -1 > "$R/kernel"
  echo "-- Ubuntu $u: kernel $(cat "$R/kernel"), $(grep -c '^Package:' "$R/var/lib/dpkg/status") packages"
  for c in ${ONLY:-clean ubuntu-driver nvidia-595 lambda old-gpu old-gpu-lambda}; do
    [[ $u == 26.04 && $c == *lambda || $u == 26.04 && $c == old-gpu ]] && continue
    GPU=2684 want=nvidia-dkms-open ver=620 cuda=13-3; if [[ $c == old-gpu* ]]; then GPU=1b80 want=nvidia-dkms-580 ver=580 cuda=12-6; fi; export GPU
    R="$W/$u-$c"; cp -a "$B" "$R"; sed -i "s#$B#$R#g" "$R/apt.conf"
    case $c in
      ubuntu-driver) mv "$R/etc/apt/sources.list.d/cuda.list" "$R/c"; d=$(A apt-cache pkgnames nvidia-driver- | grep -E '^nvidia-driver-[0-9]+-open$' | sort -V | tail -1); pretend "$d" nvidia-settings || no "$u $c setup"; mv "$R/c" "$R/etc/apt/sources.list.d/cuda.list"; echo "   has $d" ;;
      nvidia-595) pretend nvidia-driver-pinning-595 || no setup; printf 'Package: src:nvidia-graphics-drivers:any src:nvidia-kmod-open:any src:cuda-drivers:any src:nvidia-open:any src:nvidia-modprobe src:nvidia-persistenced src:nvidia-settings src:nvidia-xconfig\nPin: version 595*\nPin-Priority: 1000\n' > "$R/etc/apt/preferences.d/t"; pretend nvidia-open || no "$u $c setup"; rm "$R/etc/apt/preferences.d/t" ;;
      *lambda) code=noble; [[ $u == 22.04 ]] && code=jammy; flavor=-open; [[ $c == old-gpu* ]] && flavor=""; echo "deb [trusted=yes arch=amd64] http://archive.lambdalabs.com/ubuntu $code main" > "$R/etc/apt/sources.list.d/lambda.list"; printf 'Package: *\nPin: origin archive.lambdalabs.com\nPin-Priority: 1001\n' > "$R/etc/apt/preferences.d/lambda"; A apt-get update -qq >/dev/null 2>&1; pretend "nvidia-driver-570$flavor" lambda-stack-cuda || no "$u $c setup"; echo "   $(grep -c '^Version:.*lambda' "$R/var/lib/dpkg/status") Lambda packages" ;;
    esac
    if step "$u" > "$R/out" 2>&1 && grep -qE "^Inst $want .*\\($ver\\." "$R/sim" && grep -q "^Inst cuda-toolkit-$cuda " "$R/sim" && grep -qE "^Inst libnccl-dev .*cuda${cuda%%-*}[.]" "$R/sim" && ! grep -qE '^(Remv|Purg) (ubuntu-desktop-minimal|gnome-shell|gdm3|network-manager) ' "$R/sim"; then
      ok "$u $c"; else no "$u $c"; tail -n 12 "$R/out"; fi
    grep -E 'Removing:' "$R/out"; grep -E '^(Remv|Purg)' "$R/sim" | awk '{print $2}' | tr '\n' ' ' | cut -c1-500; echo
  done
done
echo "sim_apt: pass=$pass fail=$fail"; (( fail == 0 ))
