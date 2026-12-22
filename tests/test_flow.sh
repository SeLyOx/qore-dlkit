#!/usr/bin/env bash
# The installer's flow with fake system commands, in a sandbox copy (every system path moved under a temp folder).
# Run as an ordinary user or root; nothing on this computer is touched.  bash tests/test_flow.sh
# shellcheck disable=SC2034  # r is read inside the quoted conditions
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
W=$(mktemp -d /tmp/qflow.XXXXXX); trap 'rm -rf "$W"' EXIT
pass=0 fail=0
t() { if eval "$2"; then pass=$((pass+1)); echo "ok   $1"; else fail=$((fail+1)); echo "FAIL $1"; tail -n 6 "$S/out" | sed 's/^/       | /'; fi; }
has() { grep -qF -- "$1" "$S/out"; }
logged() { grep -qE -- "$1" "$S/calls" 2>/dev/null; }

new() {   # a fresh pretend computer
  S="$W/$1"; mkdir -p "$S"/{bin,tmp,etc/apt/{sources.list.d,preferences.d,trusted.gpg.d},etc/profile.d,usr/local/bin,run,var/log,boot,lib/modules/6.17.0-1-generic/build,sys/module,srv/locks}
  : > "$S/calls"; : > "$S/boot/vmlinuz-6.17.0-1-generic"; echo '# users file' > "$S/etc/bash.bashrc"
  printf 'ID=ubuntu\nVERSION_ID="24.04"\n' > "$S/etc/os-release"
  cp "$here"/locks/*.txt "$S/srv/locks/"
  # a real Docker on this computer must not be seen
  sed -E -e "s#/usr/bin/python3 #@PY@ #; s#(^|[ =\"(<'])/(etc|opt|run|var|boot|sys|lib/modules|usr/local/bin|usr/local/cuda-13.3|usr/lib/python3|usr/share|tmp)/#\1$S/\2/#g; s#find /boot #find $S/boot #; s#@PY@#$S/bin/python3#" \
    -e 's/\(\( EUID == 0 \)\)/(( ${FAKE_EUID:-0} == 0 ))/g' \
    -e "s#have docker#[[ -e $S/bin/docker ]]#; s#timeout 30 docker#timeout 30 $S/bin/docker#" "$here/install-qore-dlkit.sh" > "$S/srv/install-qore-dlkit.sh"
  cat > "$S/bin/mock" <<'M'
#!/usr/bin/env bash
n=$(basename "$0"); echo "$n $*" >> "$S/calls"
case "$n" in
  lspci) cat "$S/lspci" 2>/dev/null ;;
  uname) [[ "$1" == -m ]] && echo "${ARCH:-x86_64}" || echo "${KERNEL:-6.17.0-1-generic}" ;;
  df) printf 'Avail\n%sG\n' "${FREE:-100}" ;;
  mokutil) [[ "$1" != --sb-state ]] || echo "SecureBoot ${SB:-disabled}" ;;
  curl) for a; do :; done; out=$(sed -E 's/.*-o ([^ ]+).*/\1/' <<< "$*"); [[ "$a" == */cuda-keyring* ]] && { echo key > "$out"; exit 0; }; cp "$S/srv/${a#http://q/}" "$out" ;;
  apt-get) [[ ! -e "$S/dockerfail" || " $* " != *" nvidia-container-toolkit"* ]] || exit 1
    [[ " $* " != *" docker.io "* || " $* " == *" -s "* ]] || ln -sf mock "$S/bin/docker"
    case " $* " in *" -s "*) cat "$S/sim" 2>/dev/null; [[ ! -e "$S/simfail" ]] ;; *--download-only*) [[ ! -e "$S/dlkill" ]] || { kill -KILL $PPID; exit 1; }; [[ ! -e "$S/dlint" ]] || { kill -TERM $PPID; exit 1; }; [[ ! -e "$S/dlfail" ]] ;; *" nvidia-open "*|*" nvidia-driver-580"*) : > "$S/driver" ;; *" nvidia-driver-pinning-"*) [[ ! -e "$S/etc/apt/preferences.d/qore-dlkit-keep-driver" ]] ;; esac ;;
  # A last line that comes late: a reader that has already closed the pipe would break the installer (pipefail).
  apt-cache) case "$1 $2" in "policy nvidia-open") echo "  Candidate: ${CAND:-620.70.10-1ubuntu1}" ;; "policy nvidia-driver-580"*) echo "  Candidate: 580.196.11-1ubuntu1" ;; "policy libnvidia-gl:i386") echo "  Candidate: 620.70.10-1ubuntu1" ;; policy*) echo "  Candidate: (none)" ;; show*) echo x ;; "madison libnccl-dev") printf ' libnccl-dev | 2.32.7-1+cuda13.5 | x\n libnccl-dev | 2.32.7-1+cuda13.3 | x\n libnccl-dev | 2.32.7-1+cuda12.9 | x\n' ;; esac; sleep 0.03; echo " late line" ;;
  dpkg-query) [[ ! -e "$S/dpkgfail" ]] || exit 2; cat "$S/pkgs" 2>/dev/null; exit 0 ;;
  modinfo) [[ -e "$S/driver" && ! -e "$S/nobuild" ]] && echo "${BUILT:-620.70.10}" ;;
  sudo) FAKE_EUID=0 exec "$@" ;;
  systemctl) case "$1" in cat) [[ ! -e "$S/nosvc" ]] ;; is-active) [[ ! -e "$S/inactive" ]] ;; esac ;;
  docker) [[ "$1" != info ]] || { [[ -e "$S/etc/docker/daemon.json" ]] && echo '{"nvidia":{},"runc":{}}' || echo '{"runc":{}}'; } ;;
  nvidia-ctk) [[ ! -e "$S/ctkfail" ]] || exit 1; mkdir -p "$S/etc/docker"; echo '{"runtimes": {"nvidia": {}}}' > "$S/etc/docker/daemon.json" ;;
  python3) [[ "$*" == *"-m venv"* ]] || exit 1; for d; do :; done; mkdir -p "$d/bin" "$d"/lib/python3.{10,12,14}/site-packages; ln -s "$S/bin/python" "$d/bin/python" ;;
  python) case "$*" in *"pip install"*) p=""; for a; do [[ "$p" != -r ]] || cp "$a" "$S/used-$(basename "$a")"; p=$a; done; [[ "$*" != *--target* ]] || mkdir -p "${@: -1}"; [[ ! -e "$S/pipfail" ]] ;; "-s -"|"-u -s -") in=$(cat); [[ -z "${CUDA_VISIBLE_DEVICES+x}" ]] || echo "CVD=$CUDA_VISIBLE_DEVICES" >> "$S/calls"; if grep -q "import tensorflow" <<< "$in"; then echo "TF_GPU=$TF_GPU" >> "$S/calls"; [[ ! -e "$S/tfrc" ]] || exit "$(cat "$S/tfrc")"
      elif grep -q "nccl.all_reduce" <<< "$in"; then echo "MULTI" >> "$S/calls"; exit "$(cat "$S/multirc" 2>/dev/null || echo 0)"; else [[ ! -e "$S/checkfail" ]]; fi ;; esac ;;
  nvidia-smi) case "$1" in --query-gpu=*) cat "$S/smi" 2>/dev/null ;; topo) echo "        GPU0    GPU1"; echo "GPU0     X      PIX"; echo ""; echo "Legend: long text" ;; esac ;;
esac
M
  chmod +x "$S/bin/mock"; for c in lspci uname df mokutil curl apt-get apt-cache dpkg-query dpkg modinfo dkms sudo python3 python systemctl nvidia-ctk nvidia-smi; do ln -s mock "$S/bin/$c"; done
  echo '01:00.0 "0300" "10de" "2684" -ra1 "1043" "889a"' > "$S/lspci"
  # the key fixture is not NVIDIA's real file
  sed -i "s/^  \[2[46].04\]=.*/&/; s/d2a6b11c096396d868758b86dab1823b25e14d70333f1dfa74da5ddaf6a06dba/$(echo key | sha256sum | cut -d' ' -f1)/" "$S/srv/install-qore-dlkit.sh"
}
q() { env "${E[@]}" S="$S" PATH="$S/bin:/usr/bin:/bin" QORE_URL=http://q bash "$S/srv/install-qore-dlkit.sh" "$@" > "$S/out" 2>&1 < /dev/null; }
cmd() { env "${E[@]}" S="$S" PATH="$S/bin:/usr/bin:/bin" QORE_URL=http://q bash "$S/usr/local/bin/qore-dlkit" "$@" > "$S/out" 2>&1 < /dev/null; }
E=(A=1)

new clean; T="$S/usr/local/bin"; sed -i 's#/usr/local/cuda-${CUDA}/bin#$S/usr/local/cuda-${CUDA}/bin#; s#exec /usr/local/cuda-#exec '"$S"'/usr/local/cuda-#' "$S/srv/install-qore-dlkit.sh"
mkdir -p "$S/usr/local/cuda-13.3/bin"; for c in nvcc ptxas cuda-gdb; do printf '#!/bin/sh\necho "real %s $*"\n' $c > "$S/usr/local/cuda-13.3/bin/$c"; chmod +x "$S/usr/local/cuda-13.3/bin/$c"; done; echo mine > "$T/ptxas"
q --yes; r=$?
t "licences: NCCL, adult, data-centre on the screen; acceptance logged" 'has "nccl/sla" && has "you are an adult" && has "not licensed for data-centre use" && grep -qE "^Licences accepted [0-9-]+T.* \(by --yes\):" "$S/out"'
t "NCCL developer files for this CUDA" 'logged "install.* libnccl2=2.32.7-1.cuda13.5 libnccl-dev=2.32.7-1.cuda13.5"'
t "nvcc works outside a terminal, others' files kept" '[[ "$("$T/nvcc" -c "a b")" == "real nvcc -c a b" && -x "$T/cuda-gdb" && ! -e "$T/nvlink" && "$(cat "$T/ptxas")" == mine ]]'
t "clean install" '(( r == 0 )) && has "sudo reboot" && [[ -e "$S/driver" && "$(readlink "$S/opt/qore/current")" == 2026.12 ]]'
t "python sets before the driver" '(( $(grep -n "pip install" "$S/calls" | tail -1 | cut -d: -f1) < $(grep -n "nvidia-driver-pinning" "$S/calls" | head -1 | cut -d: -f1) ))'
t "hashes enforced, live load blocked" 'logged "pip install.*--require-hashes" && grep -q "install nvidia /bin/false" "$S/run/modprobe.d/qore-dlkit.conf"'
t "commands, PATH, no leftovers" '[[ -x "$S/usr/local/bin/qore-dlkit" ]] && grep -q "opt/qore/2026.12/cuda12" "$S"/opt/qore/2026.12/main/lib/python3.12/site-packages/qore-cuda12.pth && grep -q "# qore-dlkit$" "$S/etc/bash.bashrc" && ! ls -d "$S"/opt/qore/tmp.* 2>/dev/null'
t "Ubuntu's own Python finds the packages, after its own" '/usr/bin/python3 -c "
import sys; sys.version_info=(3,12,0); n=len(sys.path); exec(open(sys.argv[1]).read()); a=sys.path[n:]
exec(open(sys.argv[1]).read()); assert len(sys.path)==n+2 and a[0].endswith(\"main/lib/python3.12/site-packages\") and a[1].endswith(\"current/cuda12\")
sys.version_info=(3,14,0); sys.path[n:]=[]; exec(open(sys.argv[1]).read()); assert len(sys.path)==n" "$S/usr/lib/python3/dist-packages/qore-dlkit.pth"'
cmd check; r=$?; t "check before the restart says restart" '(( r != 0 )) && has "restart the computer"'
mkdir -p "$S/sys/module/nvidia"; echo 570.1 > "$S/sys/module/nvidia/version"; cmd check; r=$?; t "old driver still running says restart" '(( r != 0 )) && has "old one is still running"'
echo 620.70.10 > "$S/sys/module/nvidia/version"; cmd check; r=$?; t "check passes after the restart" '(( r == 0 )) && has "PASS - this computer is ready"'
: > "$S/checkfail"; cmd check; r=$?; rm "$S/checkfail"; t "a failed test exits 1" '(( r == 1 )) && has "FAILED"'
q --yes; r=$?; t "second run skips Python, one bashrc line" '(( r == 0 )) && has "already installed" && (( $(grep -c "# qore-dlkit$" "$S/etc/bash.bashrc") == 1 ))'
cmd rollback; r=$?; t "rollback with nothing to go back to" '(( r != 0 )) && has "no earlier release"'
sed -i 's/^QORE_RELEASE=.*/QORE_RELEASE=2027.01/' "$S/srv/install-qore-dlkit.sh"; : > "$S/checkfail"; q --yes; r=$?
t "failed update keeps the old set" '(( r != 0 )) && [[ "$(readlink "$S/opt/qore/current")" == 2026.12 ]]'
rm "$S/checkfail"; q --yes; t "update switches" '[[ "$(readlink "$S/opt/qore/current")" == 2027.01 && "$(readlink "$S/opt/qore/previous")" == 2026.12 ]]'
cmd rollback; t "rollback" '[[ "$(readlink "$S/opt/qore/current")" == 2026.12 && "$(readlink "$S/opt/qore/previous")" == 2027.01 ]]'
cmd; t "command alone shows help" 'has "qore-dlkit rollback"'
cmd uninstall; t "uninstall" '[[ ! -e "$T/nvcc" && -e "$T/ptxas" && ! -e "$S/opt/qore" && ! -e "$S/usr/local/bin/qore-dlkit" && ! -e "$S/usr/lib/python3/dist-packages/qore-dlkit.pth" && "$(cat "$S/etc/bash.bashrc")" == "# users file" ]]'

new piped; env S="$S" FAKE_EUID=1000 PATH="$S/bin:/usr/bin:/bin" QORE_URL=http://q bash -s -- --yes < "$S/srv/install-qore-dlkit.sh" > "$S/out" 2>&1; r=$?
t "piped link, ordinary user" '(( r == 0 )) && logged "^sudo " && [[ -e "$S/driver" && -x "$S/usr/local/bin/qore-dlkit" ]] && ! ls "$S"/tmp/qore-dlkit.* 2>/dev/null'
new noyes; env S="$S" PATH="$S/bin:/usr/bin:/bin" QORE_URL=http://q setsid -w bash "$S/srv/install-qore-dlkit.sh" > "$S/out" 2>&1 < /dev/null; r=$?
t "no terminal, no --yes: stops" '(( r != 0 )) && has "add: --yes" && ! logged "^apt-get"'

new os; sed -i 's/24.04/25.10/' "$S/etc/os-release"; q --yes; r=$?; t "refuses: 25.10" '(( r != 0 )) && has "22.04, 24.04 or 26.04" && ! logged "^apt-get"'
new jammy; sed -i 's/24.04/22.04/' "$S/etc/os-release"; sed -i "s/d93190d50b98ad4699ff40f4f7af50f16a76dac3bb8da1eaaf366d47898ff8df/$(echo key | sha256sum | cut -d' ' -f1)/" "$S/srv/install-qore-dlkit.sh"; q --yes; r=$?
t "22.04 installs" '(( r == 0 )) && logged "ubuntu2204/x86_64/cuda-keyring" && logged "install.* nvidia-open "'
new sb; E=(SB=enabled); mkdir -p "$S/var/lib/shim-signed/mok"; : > "$S/var/lib/shim-signed/mok/MOK.der"; q --yes; r=$?
t "Secure Boot: installs, explains the key" '(( r == 0 )) && has "mokutil --import" && has "Enroll MOK" && logged "install -y shim-signed"'
new wsl; E=(KERNEL=6.6.87.2-microsoft-standard-WSL2); q --yes; r=$?; t "refuses: WSL" '(( r != 0 )) && has "Windows Subsystem" && ! logged "^apt-get"'
new disk; E=(FREE=12); q --yes; r=$?; t "refuses: disk" '(( r != 0 )) && has "there are 12 GB" && ! logged "^apt-get"'
gpu() { printf '0%s:00.0 "0300" "10de" "%s" "" ""\n' "$1" "$2"; }
new gtx1080; E=(BUILT=580.196.11); gpu 1 1b80 > "$S/lspci"; q --yes; r=$?; E=(A=1)
t "GTX 1080: driver 580, CUDA 12.6, its own Python set" '(( r == 0 )) && logged "install.* nvidia-driver-580 build-essential cuda-toolkit-12-6 libnccl2=2.32.7-1.cuda12.9 " && logged "pip install.*whl/cu126" && ! logged "install.* nvidia-open "'
gpu 1 2684 > "$S/lspci"; q --yes; r=$?; t "GPU upgraded later: the new set" '(( r == 0 )) && logged "pip install.*whl/cu132" && [[ "$(readlink "$S/opt/qore/current")" == 2026.12 && "$(readlink "$S/opt/qore/previous")" == 2026.12-old ]]'
new mixed; { gpu 1 1b80; gpu 2 2b85; } > "$S/lspci"; q --yes; r=$?; t "refuses: GTX 1080 with RTX 5090" '(( r != 0 )) && has "Remove one of them" && ! logged "^apt-get"'
new kepler; gpu 1 1004 > "$S/lspci"; q --yes; r=$?; t "refuses: GTX 780" '(( r != 0 )) && has "older than the GTX 900" && ! logged "^apt-get"'
new old2604; sed -i 's/24.04/26.04/' "$S/etc/os-release"; gpu 1 1b80 > "$S/lspci"; q --yes; r=$?; t "refuses: GTX 1080 on 26.04" '(( r != 0 )) && has "Use Ubuntu 24.04" && ! logged "^apt-get"'
new d580; E=(BUILT=580.196.11); q --yes --driver=580; r=$?; E=(A=1); t "--driver=580 on a new card: open module" '(( r == 0 )) && logged "install.* nvidia-driver-580-open "'
new keep; mkdir -p "$S/sys/module/nvidia"; echo 610.57.04 > "$S/sys/module/nvidia/version"; : > "$S/driver"; E=(BUILT=610.57.04); q --yes --driver=keep; r=$?; E=(A=1)
t "--driver=keep: driver untouched, tested at once" '(( r == 0 )) && ! logged "nvidia-driver-pinning" && logged "cuda-toolkit-13-3" && has "PASS - this computer is ready" && logged "install.*--no-remove" && grep -q "Pin-Priority: -1" "$S/etc/apt/preferences.d/qore-dlkit-keep-driver"'
new samebranch; mkdir -p "$S/sys/module/nvidia"; echo 620.10 > "$S/sys/module/nvidia/version"; q --yes; r=$?; t "newer build of the running branch: restart, command installed" '(( r == 0 )) && has "sudo reboot" && [[ -x "$S/usr/local/bin/qore-dlkit" ]]'
new tf; mkdir -p "$S/sys/module/nvidia"; echo 620.70.10 > "$S/sys/module/nvidia/version"; : > "$S/driver"; q --yes; t "TensorFlow must use an RTX 4090" 'logged "TF_GPU=1"'
echo 1 > "$S/tfrc"; cmd check; r=$?; t "TensorFlow broken: FAILED" '(( r == 1 )) && has "FAILED"'
echo 2 > "$S/tfrc"; gpu 1 2b85 > "$S/lspci"; cmd check; r=$?; t "Blackwell: PASS names TensorFlow" '(( r == 0 )) && logged "TF_GPU=0" && has "on the processor only"'
q --yes --repair; t "--repair installs Python again" '! has "already installed"'
mkdir -p "$S/old"; : > "$S/pipfail"; q --yes --repair; r=$?; rm "$S/pipfail"; t "failed --repair: the set in use stays" '(( r != 0 )) && [[ -e "$S/opt/qore/2026.12/.complete" && ! -e "$S/opt/qore/2026.12.old" ]]'
new pinned; printf 'ii  nvidia-driver-pinning-620 620-2\n' > "$S/pkgs"; : > "$S/dlfail"; q --yes; t "stopped update keeps the pin it found" '! logged "dpkg --purge nvidia-driver-pinning"'
new pin595; printf 'ii  nvidia-driver-pinning-595 595-1\n' > "$S/pkgs"; : > "$S/dlfail"; q --yes; t "stopped install puts another pin back" 'logged "install -y nvidia-driver-pinning-595"'
new keepfull; mkdir -p "$S/sys/module/nvidia"; echo 610.57.04 > "$S/sys/module/nvidia/version"; : > "$S/driver"; E=(BUILT=610.57.04); q --yes --driver=keep; : > "$S/dlfail"; E=(A=1); q --yes; K="$S/etc/apt/preferences.d/qore-dlkit-keep-driver"
t "stopped install after keep: the block is back" 'has "download failed" && [[ -e "$K" ]]'
rm "$S/dlfail"; q --yes; r=$?; t "full install after keep works" '(( r == 0 )) && [[ ! -e "$K" ]] && logged "install.* nvidia-open "'
new keep570; mkdir -p "$S/sys/module/nvidia"; echo 570.207 > "$S/sys/module/nvidia/version"; q --yes --driver=keep; r=$?; t "refuses: keep 570" '(( r != 0 )) && has "580 or newer" && ! logged "^apt-get"'
new i386; printf 'ii  libnvidia-gl-570:i386 570.1\n' > "$S/pkgs"; q --yes; r=$?; t "32-bit driver libraries follow" '(( r == 0 )) && logged "libnvidia-gl-570:i386- libnvidia-gl:i386 nvidia-open"'
new nogpu; : > "$S/lspci"; q --yes; r=$?; t "no GPU: installs with a warning" '(( r == 0 )) && has "No NVIDIA GPU was found"'

new pip; : > "$S/pipfail"; q --yes; r=$?; t "pip fails: driver untouched" '(( r != 0 )) && has "driver was not changed" && ! logged "nvidia-driver-pinning" && [[ ! -e "$S/opt/qore/current" ]]'
new tamper; echo '# x' >> "$S/srv/locks/main-py3.12.txt"; q --yes; r=$?; t "changed version list refused" '(( r != 0 )) && has "does not match this installer" && ! logged "pip install"'
lam() { echo 'deb http://archive.lambdalabs.com/ubuntu noble main' > "$S/etc/apt/sources.list.d/lambda-repository.list"; printf 'ii  lambda-stack-cuda 0.1.17\nii  nvidia-driver-570-open 570.207-0lambda0\n' > "$S/pkgs"; }
new protect; lam; echo 'Remv gnome-shell [46]' > "$S/sim"; q --yes; r=$?; t "would remove the desktop: stops, Lambda kept" '(( r != 0 )) && has "apt would also remove: gnome-shell" && [[ ! -e "$S/driver" && -e "$S/etc/apt/sources.list.d/lambda-repository.list" ]]'
new dpkgfail; lam; : > "$S/dpkgfail"; q --yes; r=$?; t "dpkg cannot list packages: stops" '(( r != 0 )) && has "cannot list the installed" && [[ ! -e "$S/driver" ]]'
new kern; echo 'Purg linux-image-6.17.0-1-generic [1]' > "$S/sim"; q --yes; r=$?; t "would remove the running kernel: stops" '(( r != 0 )) && [[ ! -e "$S/driver" ]]'
new dl; lam; : > "$S/dlfail"; q --yes; r=$?; t "driver download fails: nothing removed" '(( r != 0 )) && has "driver was not changed" && [[ ! -e "$S/driver" && -e "$S/etc/apt/sources.list.d/lambda-repository.list" ]]'
L="etc/apt/sources.list.d/lambda-repository.list"
t "stopped install: NVIDIA's repository and pin go again" 'logged "dpkg --purge cuda-keyring" && logged "dpkg --purge nvidia-driver-pinning-620"'
new intr; lam; : > "$S/dlint"; q --yes; r=$?; t "interrupted download: Lambda back, no leftovers" '(( r != 0 )) && grep -q lambdalabs "$S/$L" && [[ ! -e "$S/var/backups/qore-dlkit/pending" && ! -e "$S/driver" ]] && ! ls -d "$S"/opt/qore/tmp.* 2>/dev/null'
new killed; lam; : > "$S/dlkill"; q --yes; rm "$S/dlkill"; : > "$S/dlfail"; q --yes; r=$?; t "killed, run again, stopped: Lambda still comes back" '(( r != 0 )) && grep -q lambdalabs "$S/$L" && ! ls -d "$S"/opt/qore/tmp.* 2>/dev/null'
new aws; echo 'deb https://example.com/aws x' > "$S/etc/apt/sources.list.d/aws-lambda-tools.list"; q --yes; t "someone else's *lambda* file is left alone" '[[ -e "$S/etc/apt/sources.list.d/aws-lambda-tools.list" ]]'
new umask; (umask 077; lam; : > "$S/dlfail"; q --yes); r=1; t "umask 077: folders stay readable" '[[ "$(stat -c %a "$S/opt/qore")" == 755 ]] && ! grep -q PIP_USER "$S/srv/../etc/profile.d/"* 2>/dev/null'
new usr; E=(FREE=14); q --yes; r=$?; E=(A=1); t "refuses: /usr too small" '(( r != 0 )) && ! logged "^apt-get"'
new lam; lam; q --yes; r=$?; t "Lambda replaced" '(( r == 0 )) && logged "install.* lambda-stack-cuda- nvidia-driver-570-open- " && [[ ! -e "$S/$L" && -e "$S/var/backups/qore-dlkit/replaced$S/$L" ]]'
new pin; E=(CAND=595.1); q --yes; r=$?; E=(A=1); t "another pin in the way: stops" '(( r != 0 )) && has "instead of 620" && [[ ! -e "$S/driver" ]]'
new build; : > "$S/nobuild"; q --yes; r=$?; t "driver does not build: says so, not active" '(( r != 0 )) && has "did not build for kernel" && [[ ! -e "$S/opt/qore/current" ]]'
# The choice of parts (choice screen, --skip, --docker)
new parts; q --yes --docker --skip=cuda,tensorflow; r=$?; U="$S/used-main-use.txt"
t "--docker --skip: Docker after the driver, no CUDA" '(( r == 0 )) && logged "install.* nvidia-open build-essential$" && logged "install -y --no-install-recommends --no-remove docker.io nvidia-container-toolkit$" && ! logged "cuda-toolkit" && logged "nvidia-ctk runtime configure --runtime=docker"'
t "--skip=tensorflow: no TensorFlow folder, no Keras, TensorBoard stays" '! grep -q "^keras==" "$U" && grep -q "^tensorboard==" "$U" && grep -q "^torch==" "$U" && grep -q "^jax==" "$U" && [[ ! -e "$S/used-cuda12-use.txt" ]] && ! logged "pip install.*--target"'
t "choice recorded" '[[ "$(cat "$S/opt/qore/2026.12/.parts")" == "pytorch jax docker" ]]'
mkdir -p "$S/sys/module/nvidia"; echo 620.70.10 > "$S/sys/module/nvidia/version"; cmd check; r=$?
t "check: only what was chosen, Docker included" '(( r == 0 )) && has "PASS  Docker" && ! logged "TF_GPU="'
rm "$S/etc/docker/daemon.json"; cmd check; r=$?; t "check: Docker not set up is a FAIL" '(( r == 1 )) && has "FAIL  Docker"'
q --yes --docker --skip=cuda,tensorflow; t "same choice again: Python skipped" 'has "already installed"'
q --yes --all --skip=cuda,docker; t "--all: other frameworks, Python built again" '! has "already installed" && grep -q "^tensorflow==" "$S/used-cuda12-use.txt" && [[ "$(cat "$S/opt/qore/2026.12/.parts")" == "pytorch tensorflow jax" ]]'
new nofw; q --yes --skip=pytorch,jax,tensorflow; r=$?; U="$S/used-main-use.txt"
t "no frameworks: CUDA libraries left out, pynvml kept" '(( r == 0 )) && ! grep -qE "^(torch|jax|keras|nvidia-cublas|cuda-toolkit)==" "$U" && grep -q "^nvidia-ml-py==" "$U" && grep -q "^numpy==" "$U"'
new havedocker; ln -s mock "$S/bin/docker"; q --yes --docker; t "Docker already there: only NVIDIA's part" 'logged "install.* nvidia-container-toolkit" && ! logged "docker.io"'
q --yes --docker; t "Docker already set up: not set up or restarted again" '(( $(grep -c "^nvidia-ctk" "$S/calls") == 1 && $(grep -c "^systemctl restart docker" "$S/calls") == 1 ))'
new badskip; q --yes --skip=driver; r=$?; t "--skip=driver refused" '(( r != 0 )) && has "--skip takes" && ! logged "^apt-get"'
K="etc/apt/preferences.d/qore-dlkit-keep-driver"
new keepdocker; mkdir -p "$S/sys/module/nvidia"; echo 610.57.04 > "$S/sys/module/nvidia/version"; : > "$S/driver"; E=(BUILT=610.57.04); q --yes --driver=keep --docker --skip=cuda; r=$?; E=(A=1)
t "--driver=keep --docker: only Docker, the driver stays blocked" '(( r == 0 )) && logged "install -y --no-install-recommends --no-remove docker.io nvidia-container-toolkit$" && ! logged "cuda-toolkit" && grep -qF "/^(lib)?nvidia-([^c]|c[^o]|co[^n])/" "$S/$K"'
new keepnothing; mkdir -p "$S/sys/module/nvidia"; echo 610.57.04 > "$S/sys/module/nvidia/version"; : > "$S/driver"; E=(BUILT=610.57.04); q --yes --driver=keep --skip=cuda; r=$?; E=(A=1)
t "--driver=keep --skip=cuda: no repository, no apt install" '(( r == 0 )) && ! logged "cuda-keyring" && ! logged "no-remove" && has "PASS - this computer is ready"'
new jammyjax; sed -i 's/24.04/22.04/' "$S/etc/os-release"; sed -i "s/d93190d50b98ad4699ff40f4f7af50f16a76dac3bb8da1eaaf366d47898ff8df/$(echo key | sha256sum | cut -d' ' -f1)/" "$S/srv/install-qore-dlkit.sh"; q --yes --skip=tensorflow; r=$?
t "22.04 JAX without TensorFlow: JAX's CUDA part only" '(( r == 0 )) && grep -q "^jax-cuda12-plugin==" "$S/used-cuda12-use.txt" && ! grep -q "^tensorflow==" "$S/used-cuda12-use.txt"'
new drift; q --yes; : > "$S/dlfail"; q --yes --skip=tensorflow; r=$?; rm "$S/dlfail"
t "rebuilt, then the driver step stops: the choice is still recorded" '(( r != 0 )) && [[ "$(cat "$S/opt/qore/2026.12/.parts")" == "cuda pytorch jax" ]]'
q --yes; r=$?; t "run again without options: the earlier choice stays" '(( r == 0 )) && has "already installed" && ! grep -q tensorflow "$S/opt/qore/2026.12/.parts"'
new killedrebuild; q --yes; mv "$S/opt/qore/2026.12" "$S/opt/qore/2026.12.old"; mkdir "$S/opt/qore/2026.12"; q --yes --skip=tensorflow; r=$?
t "rebuild killed half-way, other choice: built again" '(( r == 0 )) && ! has "already installed" && [[ "$(cat "$S/opt/qore/2026.12/.parts")" == "cuda pytorch jax" && ! -e "$S/opt/qore/2026.12.old" ]]'
new dockersvc; : > "$S/nosvc"; q --yes --docker; r=$?
t "Docker not the system service: the rest is installed, the reason given" '(( r != 0 )) && has "Docker was not set up" && has "Snap, rootless, Podman" && [[ -x "$S/usr/local/bin/qore-dlkit" && -L "$S/opt/qore/current" ]]'
new cancel; printf '#!/bin/sh\nexit 1\n' > "$S/bin/whiptail"; chmod +x "$S/bin/whiptail"
printf 'y\n' | env S="$S" PATH="$S/bin:/usr/bin:/bin" QORE_URL=http://q script -qec "bash $S/srv/install-qore-dlkit.sh" /dev/null > "$S/out" 2>&1; r=$?
t "choice screen cancelled: nothing changed" '(( r != 0 )) && has "Stopped. Nothing was installed" && ! logged "^apt-get"'
new keepold; mkdir -p "$S/sys/module/nvidia"; echo 610.57.04 > "$S/sys/module/nvidia/version"; : > "$S/driver"; printf 'Package: nvidia-* libnvidia-*\nPin: origin developer.download.nvidia.com\nPin-Priority: -1\n' > "$S/$K"
E=(BUILT=610.57.04); q --yes --driver=keep --docker; E=(A=1); t "--driver=keep: an older block is rewritten to let Docker's part through" 'grep -qF "co[^n]" "$S/$K"'
new small; E=(FREE=12); q --yes --skip=cuda,pytorch,tensorflow,jax; r=$?; E=(A=1); t "driver only: 12 GB free is enough" '(( r == 0 ))'
new reskip; q --yes --skip=tensorflow; q --yes --docker; r=$?
t "--docker on a re-run keeps the earlier skip" '(( r == 0 )) && has "already installed" && [[ "$(cat "$S/opt/qore/2026.12/.parts")" == "cuda pytorch jax docker" ]]'
new dockerapt; : > "$S/dockerfail"; q --yes --docker; r=$?
t "Docker packages fail: the rest installed, reason given" '(( r != 0 )) && has "could not be installed" && [[ -x "$S/usr/local/bin/qore-dlkit" ]]'
mkdir -p "$S/sys/module/nvidia"; echo 620.70.10 > "$S/sys/module/nvidia/version"; cmd check; r=$?
t "check: Docker chosen but missing is a FAIL" '(( r == 1 )) && has "FAIL  Docker: not running or not installed"'
new ctk; : > "$S/ctkfail"; q --yes --docker; r=$?; t "nvidia-ctk fails: reported" '(( r != 0 )) && has "could not be set up for the GPUs"'
new inactive; ln -s mock "$S/bin/docker"; : > "$S/inactive"; q --yes --docker; r=$?
t "Docker switched off: not started, reason given" '(( r != 0 )) && has "service is not running" && ! logged "^systemctl restart"'
new screen; cat > "$S/bin/whiptail" <<'W'
#!/bin/sh
echo "whiptail $*" >> "$S/calls"; echo '"cuda" "docker"' >&2
W
chmod +x "$S/bin/whiptail"
printf 'y\n' | env S="$S" PATH="$S/bin:/usr/bin:/bin" QORE_URL=http://q script -qec "bash $S/srv/install-qore-dlkit.sh" /dev/null > "$S/out" 2>&1; r=$?
t "choice screen: Docker unticked at first, the ticks are installed" '(( r == 0 )) && logged "checklist" && logged "docker Docker, set up to use the GPUs OFF" && logged "pytorch PyTorch ON" && [[ "$(cat "$S/opt/qore/2026.12/.parts")" == "cuda docker" ]] && logged "nvidia-ctk"'
t "answer y: logged as such" 'has "(by answer y):"'
new nanswer; printf '#!/bin/sh\necho cuda >&2\n' > "$S/bin/whiptail"; chmod +x "$S/bin/whiptail"   # never the real, waiting one
printf 'n\n' | env S="$S" PATH="$S/bin:/usr/bin:/bin" QORE_URL=http://q script -qec "bash $S/srv/install-qore-dlkit.sh" /dev/null > "$S/out" 2>&1; r=$?
t "answer n: stops, nothing installed, nothing accepted" '(( r != 0 )) && has "Stopped. Nothing was installed." && ! has "Licences accepted" && ! logged "^apt-get" && [[ ! -e "$S/driver" ]]'
# The check: a line per GPU, a narrow slot, and several GPUs working together (or hanging).
new hw; q --yes; printf '0, NVIDIA GeForce RTX 4090, 24564, 4, 16, 16\n1, NVIDIA GeForce RTX 4090, 24564, 4, 4, 16\n' > "$S/smi"
mkdir -p "$S/sys/module/nvidia"; echo 620.70.10 > "$S/sys/module/nvidia/version"; cmd check; r=$?
t "check: a line per GPU, a narrow slot named, one GPU: no multi-GPU test" '(( r == 0 )) && has "GPU 0: NVIDIA GeForce RTX 4090, 24 GB, PCIe gen 4 x16" && has "GPU 1 runs at PCIe x4; it can use x16" && ! logged "^MULTI"'
{ gpu 1 2684; gpu 2 2684; } > "$S/lspci"; cmd check; r=$?
t "two GPUs: links shown, tested together" '(( r == 0 )) && logged "^MULTI" && has "How the GPUs are connected" && has "GPU0     X      PIX" && ! has "Legend"'
echo 1 > "$S/multirc"; cmd check; r=$?; t "two GPUs that fail together: FAILED" '(( r != 0 )) && has "FAILED"'
echo 124 > "$S/multirc"; cmd check; r=$?; t "two GPUs that hang: FAIL with the BIOS hint" '(( r != 0 )) && has "no answer within 3 minutes" && has "IOMMU"'
echo 139 > "$S/multirc"; cmd check; r=$?; t "multi-GPU test crashes: FAIL with its exit status" '(( r != 0 )) && has "the test stopped (exit status 139)"'
echo 137 > "$S/multirc"; cmd check; r=$?; t "multi-GPU test killed after the grace time: the hang message" '(( r != 0 )) && has "no answer within 3 minutes"'
E=(CUDA_VISIBLE_DEVICES=0); rm "$S/multirc"; cmd check; E=(A=1); t "a hidden GPU in the user's shell: every GPU is still tested" '! logged "^CVD="'
new multiinst; { gpu 1 2684; gpu 2 2684; } > "$S/lspci"; echo 1 > "$S/multirc"; mkdir -p "$S/sys/module/nvidia"; echo 620.70.10 > "$S/sys/module/nvidia/version"; q --yes; r=$?
t "install on GPUs that do not work together: installed, clearly told" '(( r == 0 )) && [[ -L "$S/opt/qore/current" ]] && has "do not work together yet" && ! has "this computer is ready"'
t "...and the warning is repeated at the very end" '[[ "$(grep -v "^ *$" "$S/out" | tail -n 2 | head -n 1)" == *"do not work together yet"* ]]'
E=(INSTALLING=true); cmd check; r=$?; E=(A=1); t "INSTALLING in the user's shell does not soften a plain check" '(( r != 0 )) && has "FAILED"'
new nopt; { gpu 1 2684; gpu 2 2684; } > "$S/lspci"; q --yes --skip=pytorch; mkdir -p "$S/sys/module/nvidia"; echo 620.70.10 > "$S/sys/module/nvidia/version"; cmd check
t "two GPUs without PyTorch: no multi-GPU test" '! logged "^MULTI"'
new garb; q --yes; mkdir -p "$S/sys/module/nvidia"; echo 620.70.10 > "$S/sys/module/nvidia/version"; echo "garbage" > "$S/smi"; cmd check; r=$?; t "unreadable nvidia-smi output: no line, no error" '(( r == 0 )) && ! has "GPU 0:"'
echo "test_flow: pass=$pass fail=$fail"; (( fail == 0 ))
