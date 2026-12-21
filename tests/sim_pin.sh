#!/usr/bin/env bash
# Real apt, NVIDIA's live repository: the --driver=keep block must stop every NVIDIA driver package and let the container
# toolkit (Docker's GPU part) and CUDA through. Nothing is installed; root is not needed. About a minute, 20 MB in /tmp.
#   bash tests/sim_pin.sh [22.04|24.04|26.04]
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
rel=${1:-24.04}
r=$(mktemp -d /tmp/qpin.XXXXXX); trap 'rm -rf "$r"' EXIT
mkdir -p "$r"/{etc/apt/{apt.conf.d,preferences.d,sources.list.d},var/lib/{apt/lists/partial,dpkg},var/cache/apt/archives/partial}; : > "$r/var/lib/dpkg/status"
echo "deb [trusted=yes arch=amd64] https://developer.download.nvidia.com/compute/cuda/repos/ubuntu${rel//./}/x86_64/ /" > "$r/etc/apt/sources.list"
# The exact text the installer writes.
pin=$(grep -o "printf 'Package: /[^']*'" "$here/install-qore-dlkit.sh" | head -n 1 | sed "s/^printf '//; s/'$//")
[[ -n "$pin" ]] || { echo "FAIL the installer has no keep-driver block"; exit 1; }
printf '%b' "$pin" > "$r/etc/apt/preferences.d/qore-dlkit-keep-driver"
cat > "$r/apt.conf" <<C
Dir "$r"; Dir::State::status "$r/var/lib/dpkg/status"; Dir::Etc::Parts "$r/etc/apt/apt.conf.d"; Debug::NoLocking "1"; APT::Architecture "amd64"; APT::Architectures {"amd64";}; Acquire::Languages "none"; APT::Sandbox::User "";
C
export APT_CONFIG="$r/apt.conf"
apt-get update -qq >/dev/null 2>&1
pass=0 fail=0
for p in $(apt-cache pkgnames | grep -E '^(lib)?nvidia-|^cuda-drivers|^xserver-xorg-video-nvidia' | sort -u) nvidia-container-toolkit libnvidia-container1 cuda-toolkit-13-3; do
  c=$(apt-cache policy "$p" | awk '$1 == "Candidate:" {print $2}')
  case "$p" in nvidia-container*|libnvidia-container*|cuda-toolkit*) want=allowed ;; *) want=blocked ;; esac
  got=blocked; if [[ -n "$c" && "$c" != "(none)" ]]; then got=allowed; fi
  if [[ "$got" == "$want" ]]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $p: $got ($c)"; fi
done
(( pass > 20 )) || { echo "FAIL only ${pass} package names: NVIDIA's repository was not read"; fail=$((fail+1)); }
echo "sim_pin ${rel}: pass=$pass fail=$fail"; (( fail == 0 ))
