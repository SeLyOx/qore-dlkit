#!/usr/bin/env bash
# Qore Deep Learning Kit - NVIDIA driver, CUDA, PyTorch, TensorFlow, JAX and Jupyter on Ubuntu, in one command.
#
#   wget -nv -O- https://raw.githubusercontent.com/SeLyOx/qore-dlkit/main/install-qore-dlkit.sh | bash
#
# Nothing NVIDIA, PyTorch or Google made is re-hosted: every part comes from its maker's own repository, in the exact
# versions below. Safe to run again: finished parts are skipped, and a newer release is installed beside the old one.
set -Eeuo pipefail
umask 022                        # a hardened server's 077 would hide everything from ordinary users

# ----- this release ------------------------------------------------------------
QORE_RELEASE=2026.12
QORE_URL=${QORE_URL:-https://raw.githubusercontent.com/SeLyOx/qore-dlkit/main}
# Driver, CUDA for nvcc and Python set are chosen in choose_versions(). PyTorch, TensorFlow and JAX bring their own CUDA libraries.
NEED_GB=30                       # for the Python packages
NEED_USR_GB=15                   # for the driver and CUDA
# sha256 of the version locks (tools/update-locks.sh rewrites these lines)
declare -A LOCK_SHA=(
  [main-py3.10]=df7dd3257cb00335ccae26be397cdb395dc9349a804ff28d59cdd83105a03ff6
  [cuda12-py3.10]=9e6ff7b6d7c8a078665e2726b4317086130bb3a707a2512504734aa5055803b4
  [main-py3.12]=32bd494fbbcfeaf337e69c88a8076210dcf95821c92c729d5d570e83c97722d6
  [cuda12-py3.12]=ccd7b1c5f22b5893069206f2a0318f3355aedeca03ccb00b160adeafcb749cb9
  [main-py3.14]=e082193419ac971ee23aea42adf59f3041b505e630f92c9957b896b1f6319f33
  [cuda12-py3.14]=ccd7b1c5f22b5893069206f2a0318f3355aedeca03ccb00b160adeafcb749cb9
  [main-old-py3.10]=97643d25d63e9c1eca091e58c396ad2fee4fceb4911a4046236ae51c8ad5a9f3
  [cuda12-old-py3.10]=ccd7b1c5f22b5893069206f2a0318f3355aedeca03ccb00b160adeafcb749cb9
  [main-old-py3.12]=4a350fc86169b5fabf6dbc364369631eaa47f7e65e39ba2ec68b86e40fa58c71
  [cuda12-old-py3.12]=ccd7b1c5f22b5893069206f2a0318f3355aedeca03ccb00b160adeafcb749cb9
)
# sha256 of NVIDIA's cuda-keyring_1.1-1_all.deb per Ubuntu release
declare -A KEYRING_SHA=(
  [22.04]=d93190d50b98ad4699ff40f4f7af50f16a76dac3bb8da1eaaf366d47898ff8df
  [24.04]=d2a6b11c096396d868758b86dab1823b25e14d70333f1dfa74da5ddaf6a06dba
  [26.04]=f7f474b5f6a4adf987aa587920df00e713285958ef6a913dda1945a544a3099e
)

# ----- places ------------------------------------------------------------------
ROOT=/opt/qore
LOG=/var/log/qore-dlkit.log
COMMAND=/usr/local/bin/qore-dlkit
PROFILE=/etc/profile.d/qore-dlkit.sh
BASHRC=/etc/bash.bashrc
SYSTEM_PTH=/usr/lib/python3/dist-packages/qore-dlkit.pth
MOK=/var/lib/shim-signed/mok/MOK.der
APT_DIR=/etc/apt
BACKUP=/var/backups/qore-dlkit
KEEP_PIN=/etc/apt/preferences.d/qore-dlkit-keep-driver
LOAD_BLOCK=/run/modprobe.d/qore-dlkit.conf
SELF="${BASH_SOURCE[0]:-}"       # empty when piped into bash
ASSUME_YES=false
WANT_DRIVER=""
REPAIR=false
PARTS="cuda pytorch tensorflow jax"   # what is installed besides the driver; the choice screen or --skip / --docker change it
SCREEN=false
ADD_PARTS="" SKIP_PARTS=""         # --all / --docker and --skip, applied on top of the earlier choice
DOCKER_PROBLEM=""
INSTALLING=false                # the check runs inside an install: GPUs that fail together are a warning there
GPUS_APART=false                # set by that check, repeated at the end of the install
ACCEPTED=""                      # how the licences were accepted (confirm); written to the log
TERMS="https://www.nvidia.com/en-us/drivers/nvidia-license/
  https://docs.nvidia.com/cuda/eula/index.html
  https://docs.nvidia.com/deeplearning/cudnn/latest/reference/eula.html
  https://docs.nvidia.com/deeplearning/nccl/sla/index.html"
APT_TOUCHED=false               # apt sources changed, packages not yet: cleanup puts them back
UBUNTU="" PYVER="" SET="" DRIVER="" DRIVER_PKG="" CUDA="" TORCH_INDEX="" WORK=""

say()  { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }
warn() { printf '    WARNING: %s\n' "$*" >&2; }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
has_part() { [[ " $PARTS " == *" $1 "* ]]; }
fetch() { if have curl; then curl -fsSL --retry 3 -o "$2" "$1"; else wget -q -O "$2" "$1"; fi; }
apt_get() { DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 "$@" < /dev/null; }

usage() {
  cat <<TXT
Qore Deep Learning Kit ${QORE_RELEASE}

  qore-dlkit check       Test what was installed, on every GPU. No stress test.
  qore-dlkit rollback    Go back to the previous PyTorch/TensorFlow set. The driver stays.
  qore-dlkit uninstall   Remove the Python sets and commands. The driver, CUDA and Docker stay.
  qore-dlkit install     Install this release. In a terminal, a screen asks what to install.
                           --repair         install the Python packages again
                           --yes            no questions; accepts the licences (see THIRD-PARTY.md)
                           --docker         also Docker, set up to use the GPUs
                           --skip=a,b       leave out any of: cuda, pytorch, tensorflow, jax, docker
                           --all            cuda, pytorch, tensorflow and jax again, after an earlier --skip
                         A run again keeps the earlier choice; these options change it.
                           --driver=NNN     580, 595 or 620 instead of the automatic choice
                           --driver=keep    keep the driver that is running (580 or newer)

To update, run the install link again.
TXT
}

# Piped in, or not root: continue from a file, as root. stdin is the rest of the pipe, so it is closed.
become_root() {
  if (( EUID == 0 )) && [[ -f "$SELF" ]]; then return 0; fi
  local f="$SELF"
  if [[ ! -f "$f" ]]; then
    f=$(mktemp /tmp/qore-dlkit.XXXXXX)
    fetch "${QORE_URL}/install-qore-dlkit.sh" "$f" || die "Could not download ${QORE_URL}/install-qore-dlkit.sh"
  fi
  if (( EUID == 0 )); then exec env QORE_URL="$QORE_URL" bash "$f" "$@" < /dev/null; fi
  have sudo || die "Run this as root."
  exec sudo env QORE_URL="$QORE_URL" bash "$f" "$@" < /dev/null
}

cleanup() {
  set +e
  trap '' PIPE INT                 # the terminal may be gone; finish anyway
  if $APT_TOUCHED; then restore_apt; fi
  restore_python
  if [[ -n "$WORK" ]]; then rm -rf "$WORK"; fi
  return 0
}

# ----- checks before anything changes ------------------------------------------
gpu_ids() { lspci -mn -d 10de: 2>/dev/null | tr -d '"' | awk '$2 == "0300" || $2 == "0302" {print $4}' || true; }
has_nvswitch() { [[ -n "$(lspci -mn -d 10de: 2>/dev/null | tr -d '"' | awk '$2 == "0680"' || true)" ]]; }
newest_kernel() { find /boot -maxdepth 1 -name 'vmlinuz-*' 2>/dev/null | sed 's|.*/vmlinuz-||' | sort -V | tail -n 1; }
loaded_driver() { cat /sys/module/nvidia/version 2>/dev/null || true; }
secure_boot_on() { have mokutil && [[ "$(mokutil --sb-state 2>/dev/null || true)" == *"SecureBoot enabled"* ]]; }
has_desktop() { [[ -n "$(find /usr/share/xsessions /usr/share/wayland-sessions -name '*.desktop' 2>/dev/null | head -n 1)" ]]; }

# What suits this computer. RTX 20 series and newer: the newest long-term driver. Older GPUs: 580, the last driver that
# supports them, NVIDIA's other long-term branch.
choose_versions() {
  local g old="" ancient="" blackwell=""
  case "$UBUNTU" in
    22.04) PYVER=3.10 ;;
    24.04) PYVER=3.12 ;;
    26.04) PYVER=3.14 ;;
    *) die "Qore Deep Learning Kit needs Ubuntu 22.04, 24.04 or 26.04 (the long-term releases). This is ${UBUNTU:-unknown}. Nothing was changed." ;;
  esac
  for g in $(gpu_ids); do
    if   (( 16#$g < 16#1340 )); then ancient="$g"
    elif (( 16#$g < 16#1e00 )); then old="$g"
    elif (( 16#$g >= 16#2900 )); then blackwell="$g"; fi
  done
  [[ -z "$ancient" ]] || die "This NVIDIA GPU (10de:${ancient}) is older than the GTX 900 series. No current PyTorch or driver supports it. Nothing was changed."
  if [[ -n "$old" ]]; then
    [[ -z "$blackwell" ]] || die "No single NVIDIA driver supports both GPUs in this computer (10de:${old} and 10de:${blackwell}). Remove one of them. Nothing was changed."
    [[ "$UBUNTU" != 26.04 ]] || die "NVIDIA has no driver for this older GPU (10de:${old}) on Ubuntu 26.04. Use Ubuntu 24.04. Nothing was changed."
    if [[ -n "$WANT_DRIVER" && "$WANT_DRIVER" != 580 && "$WANT_DRIVER" != keep ]]; then die "Driver ${WANT_DRIVER} does not support this older GPU (10de:${old}). Use 580."; fi
    QORE_RELEASE+=-old             # a folder of its own: a newer GPU fitted later needs the other set
    SET="old-py${PYVER}" DRIVER=580 DRIVER_PKG=nvidia-driver-580 CUDA=12.6 TORCH_INDEX=https://download.pytorch.org/whl/cu126
  else
    SET="py${PYVER}" DRIVER=620 DRIVER_PKG=nvidia-open CUDA=13.3 TORCH_INDEX=https://download.pytorch.org/whl/cu132
  fi
  case "$WANT_DRIVER" in
    "") ;;
    580) DRIVER=580; if [[ -z "$old" ]]; then DRIVER_PKG=nvidia-driver-580-open; fi ;;
    595|620) DRIVER="$WANT_DRIVER" ;;
    keep)
      DRIVER=$(loaded_driver); DRIVER="${DRIVER%%.*}"
      [[ "$DRIVER" =~ ^[0-9]+$ ]] && (( DRIVER >= 580 )) || die "--driver=keep needs a running NVIDIA driver 580 or newer. Running now: ${DRIVER:-none}. Nothing was changed."
      DRIVER_PKG="" ;;
    *) die "--driver can be 580, 595, 620 or keep. Nothing was changed." ;;
  esac
}

check_system() {
  say "Checking this computer"
  local id free usr need=$NEED_GB need_usr=$NEED_USR_GB
  id=$(. /etc/os-release && printf '%s' "${ID:-}")
  UBUNTU=$(. /etc/os-release && printf '%s' "${VERSION_ID:-}")
  [[ "$id" == ubuntu ]] || die "Qore Deep Learning Kit needs Ubuntu. This is ${id:-unknown}. Nothing was changed."
  [[ "$(uname -m)" == x86_64 ]] || die "Qore Deep Learning Kit needs a 64-bit Intel or AMD computer (x86_64). Nothing was changed."
  [[ "$(uname -r)" != *[Mm]icrosoft* ]] || die "This is Windows Subsystem for Linux. Its GPU driver belongs to Windows. Nothing was changed."
  # A minimal server may not have lspci, and the GPU decides what is installed.
  if ! have lspci; then apt_get update >/dev/null || true; apt_get install -y pciutils >/dev/null || die "Could not install pciutils, which finds the GPU."; fi
  choose_versions
  choose_parts
  if [[ -z "$(python_parts)" ]]; then need=3; fi
  if ! has_part cuda; then need_usr=5; fi
  mkdir -p "$ROOT"
  free=$(df -BG --output=avail "$ROOT" | tail -n 1 | tr -dc '0-9')
  if { [[ ! -e "${ROOT}/${QORE_RELEASE}/.complete" ]] || $REPAIR; } && (( free < need )); then
    die "Qore Deep Learning Kit needs ${need} GB free for ${ROOT}; there are ${free} GB. Nothing was changed."
  fi
  if [[ ! -d "/usr/local/cuda-${CUDA}" ]]; then
    usr=$(df -BG --output=avail /usr | tail -n 1 | tr -dc '0-9')
    (( usr >= need_usr )) || die "The driver and CUDA need ${need_usr} GB free on the disk that holds /usr; there are ${usr} GB. Nothing was changed."
  fi
  if [[ -z "$(gpu_ids)" ]]; then
    warn "No NVIDIA GPU was found. Everything can still be installed, for an RTX 20 series or newer; run 'qore-dlkit check' once it is fitted."
  fi
  note "Ubuntu ${UBUNTU}, kernel $(uname -r), Python ${PYVER}, ${free} GB free"
}

part_name() {
  case "$1" in
    cuda) printf 'CUDA %s, to build GPU programs (nvcc)' "$CUDA" ;;
    pytorch) printf 'PyTorch' ;;
    tensorflow) printf 'TensorFlow and Keras' ;;
    jax) printf 'JAX' ;;
    docker) printf 'Docker, set up to use the GPUs' ;;
  esac
}
python_parts() { local p o=""; for p in pytorch tensorflow jax; do if has_part "$p"; then o+="$p "; fi; done; printf '%s' "${o% }"; }

# Like a Windows installer: a box per part, the driver always. With --yes or without a terminal: the defaults and the options.
# shortcut: no whiptail (rare; Ubuntu installs it by default) means no screen, only the list in confirm(); add a text fallback if users hit it.
choose_parts() {
  local p tags=() picked was d="${ROOT}/${QORE_RELEASE}"
  restore_python                 # a rebuild that was killed: the set it replaced comes back first
  # What is installed stays the choice, as a Windows installer ticks what is there; the options change it.
  if [[ -e "${ROOT}/current/.parts" ]]; then PARTS=$(cat "${ROOT}/current/.parts"); fi
  for p in $ADD_PARTS; do if ! has_part "$p"; then PARTS+=" $p"; fi; done
  for p in $SKIP_PARTS; do PARTS=" $PARTS "; PARTS="${PARTS/ $p / }"; done
  PARTS=$(for p in cuda pytorch tensorflow jax docker; do if has_part "$p"; then printf '%s\n' "$p"; fi; done | xargs)
  if ! $ASSUME_YES && have whiptail && { exec 3<>/dev/tty; } 2>/dev/null; then
    for p in cuda pytorch tensorflow jax docker; do
      if has_part "$p"; then tags+=("$p" "$(part_name "$p")" ON); else tags+=("$p" "$(part_name "$p")" OFF); fi
    done
    picked=$(whiptail --title "Qore Deep Learning Kit ${QORE_RELEASE}" --checklist \
      "Choose what to install. The NVIDIA driver is always installed.\nSpace ticks or unticks a box, Enter continues." \
      15 72 5 "${tags[@]}" 2>&1 >&3 <&3) || { exec 3>&-; die "Stopped. Nothing was installed. (No choice screen? Use --yes with --skip=... or --docker.)"; }
    exec 3>&-
    PARTS=$(tr -d '"' <<< "$picked")
    SCREEN=true
  fi
  # A finished set with other frameworks in it is built again.
  if [[ -e "${d}/.complete" ]]; then
    was=$(cat "${d}/.parts" 2>/dev/null || printf 'cuda pytorch tensorflow jax')
    if [[ "$(python_parts)" != "$(PARTS="$was" python_parts)" ]]; then REPAIR=true; fi
  fi
}

confirm() {
  local a p
  local d="NVIDIA driver ${DRIVER}" r="An NVIDIA driver already on this computer, and Lambda Stack, will be REPLACED."
  if [[ -z "$DRIVER_PKG" ]]; then d="(your NVIDIA driver ${DRIVER} stays)"; r="Lambda Stack, if installed, stays as it is."; fi
  printf '\nQore Deep Learning Kit %s will install:\n  %s\n' "$QORE_RELEASE" "$d"
  for p in $PARTS; do printf '  %s\n' "$(part_name "$p")"; done
  printf '  Jupyter and the usual Python tools, under %s\n' "$ROOT"
  if ! $SCREEN; then printf '  (To change this list: --skip=cuda,pytorch,tensorflow,jax or --docker)\n'; fi
  if has_part docker; then printf '  If Docker is not set up for the GPUs yet, it restarts once: running containers stop.\n'; fi
  if $REPAIR; then printf '  The Python packages are installed again.\n'; fi
  cat <<TXT

${r}
The download is up to 10 GB. Your kernel and your files are not touched.

By continuing you accept NVIDIA's licences for the driver, CUDA, cuDNN, NCCL and the other NVIDIA libraries, and
confirm you are an adult with the right to accept them (for your organisation, if you install for one):
  ${TERMS}
  More, and the other parts' licences: https://github.com/SeLyOx/qore-dlkit/blob/main/THIRD-PARTY.md
GeForce and Titan drivers are not licensed for data-centre use. NVIDIA software is subject to US export laws.
TXT
  if $ASSUME_YES; then ACCEPTED="by --yes"; return 0; fi
  { exec 3<>/dev/tty; } 2>/dev/null || die "There is no terminal to ask on. To accept and install without questions, add: --yes"
  printf '\nContinue? [y/N] ' >&3
  read -r a <&3 || a=""
  exec 3>&-
  [[ "$a" == [Yy]* ]] || die "Stopped. Nothing was installed."
  ACCEPTED="by answer y"
}

# ----- PyTorch, TensorFlow, JAX, Jupyter -------------------------------------------
# One Python, two folders: TensorFlow is built for CUDA 12 and PyTorch for CUDA 13, and NVIDIA's cuDNN and NCCL packages for the
# two write the same files. TensorFlow looks for its libraries next to itself, so it gets a folder with its own set.
lock_file() {   # <name> -> path of the verified lock
  local n="${1}-${SET}" f="${WORK}/${1}.txt" here
  here="$(dirname "$SELF")/locks/${n}.txt"
  if [[ -f "$here" ]]; then cp "$here" "$f"; else
    fetch "${QORE_URL}/locks/${n}.txt" "$f" || die "Could not download ${QORE_URL}/locks/${n}.txt"
  fi
  printf '%s  %s\n' "${LOCK_SHA[$n]}" "$f" | sha256sum -c --status \
    || die "The version list ${n}.txt does not match this installer. Download the installer again."
  printf '%s' "$f"
}

# The verified lock without the frameworks that were left out. Their shared packages (NumPy, ...) stay.
trim_lock() {   # <lock name> <verified lock> -> path of the trimmed copy
  local drop=() re out="${2%.txt}-use.txt"
  if ! has_part pytorch; then drop+=(torch torchvision torchaudio triton); fi
  if ! has_part jax; then drop+=(jax jaxlib 'jax-cuda1[0-9]-[a-z]+'); fi
  if ! has_part tensorflow; then drop+=(tensorflow keras); fi     # TensorBoard stays: PyTorch uses it too
  # Without PyTorch and JAX nothing in this folder uses NVIDIA's CUDA libraries (TensorFlow has its own in cuda12).
  if [[ "$1" == main ]] && ! has_part pytorch && ! has_part jax; then drop+=('cuda-[a-z]+' 'nvidia-[a-z0-9-]+'); fi
  re="^($(IFS='|'; printf '%s' "${drop[*]:-none}"))=="
  awk -v re="$re" '/^[a-z0-9]/ {on = ($0 !~ re || $0 ~ /^nvidia-ml-py==/)} on' "$2" > "$out"
  printf '%s' "$out"
}

pip_install() {   # <lock name> <pip options...>
  local lock
  lock=$(lock_file "$1")
  lock=$(trim_lock "$1" "$lock")
  PIP_USER=0 "${ROOT}/${QORE_RELEASE}/main/bin/python" -s -m pip install --no-input --disable-pip-version-check --no-cache-dir --progress-bar off \
    --ignore-installed --no-deps --require-hashes --only-binary :all: --extra-index-url "$TORCH_INDEX" -r "$lock" "${@:2}" \
    || die "Could not install the Python packages. The computer's driver was not changed. Run this again to retry."
}

# A --repair that did not finish: the set that was in use comes back. It is not built elsewhere, because a Python
# environment cannot be moved.
restore_python() {
  local d="${ROOT}/${QORE_RELEASE}"
  if [[ -d "${d}.old" && ! -e "${d}/.complete" ]]; then rm -rf "$d"; mv "${d}.old" "$d"; fi
  rm -rf "${d}.old"
}
install_python() {
  local d="${ROOT}/${QORE_RELEASE}" c12
  restore_python
  if [[ -e "${d}/.complete" ]] && ! $REPAIR; then say "Python packages ${QORE_RELEASE}: already installed"; return 0; fi
  say "Installing the Python packages (up to 6 GB, this takes a while)"
  if [[ -e "${d}/.complete" ]]; then mv "$d" "${d}.old"; else rm -rf "$d"; fi     # --repair, or a run that was cut off
  mkdir -p "$d"
  export TMPDIR="$WORK"            # /tmp can be a small RAM disk
  # With system packages visible, an ordinary user's 'pip install' goes to ~/.local by itself (this folder belongs to root).
  /usr/bin/python3 -m venv --system-site-packages "${d}/main"
  pip_install main
  # TensorFlow's folder; on Python 3.10 JAX's CUDA part is there too.
  c12=$(lock_file cuda12)
  if has_part tensorflow || { has_part jax && grep -q '^jax-cuda12' "$c12"; }; then
    pip_install cuda12 --target "${d}/cuda12"
    printf '%s\n' "${d}/cuda12" > "${d}/main/lib/python${PYVER}/site-packages/qore-cuda12.pth"
  fi
  if has_part pytorch; then "${d}/main/bin/python" -s -c "import torch, torchvision" || die "PyTorch was installed but does not start. The computer's driver was not changed."; fi
  if has_part jax; then "${d}/main/bin/python" -s -c "import jax" || die "JAX was installed but does not start. The computer's driver was not changed."; fi
  if has_part tensorflow; then TF_CPP_MIN_LOG_LEVEL=3 "${d}/main/bin/python" -s -c "import tensorflow, keras" || die "TensorFlow was installed but does not start. The computer's driver was not changed."; fi
  printf '%s\n' "$PARTS" > "${d}/.parts"
  : > "${d}/.complete"
  rm -rf "${d}.old"
}

activate() {    # <release>: make it the one everybody uses
  local now=""
  if [[ -L "${ROOT}/current" ]]; then now=$(readlink "${ROOT}/current"); fi
  if [[ "$now" != "$1" ]]; then
    if [[ -n "$now" && -e "${ROOT}/${now}/.complete" ]]; then ln -sfn "$now" "${ROOT}/previous"; fi
    ln -sfn "$1" "${ROOT}/current.new"
    mv -T "${ROOT}/current.new" "${ROOT}/current"
  fi
}

# nvcc and its companions for build scripts outside a terminal (sudo, services), where the PATH line below is not read.
# Someone's own command of the same name is left alone.
CUDA_TOOLS=(nvcc nvlink ptxas fatbinary cuobjdump nvdisasm nvprune cuda-gdb)
link_cuda_tools() {
  local t f
  for t in "${CUDA_TOOLS[@]}"; do
    f="$(dirname "$COMMAND")/${t}"
    [[ -x "/usr/local/cuda-${CUDA}/bin/${t}" ]] || continue
    if [[ ! -e "$f" ]] || grep -qs '# qore-dlkit$' "$f"; then
      printf '#!/bin/sh\nexec /usr/local/cuda-%s/bin/%s "$@" # qore-dlkit\n' "$CUDA" "$t" > "$f"
      chmod 0755 "$f"
    fi
  done
}
unlink_cuda_tools() {
  local t f
  for t in "${CUDA_TOOLS[@]}"; do
    f="$(dirname "$COMMAND")/${t}"
    if grep -qs '# qore-dlkit$' "$f"; then rm -f "$f"; fi
  done
}

install_commands() {
  link_cuda_tools
  if [[ "$(readlink -f "$SELF")" != "$COMMAND" ]]; then install -m 0755 "$SELF" "$COMMAND"; fi
  # Services, scheduled jobs, sudo and '#!/usr/bin/python3' scripts use Ubuntu's own Python. It finds these packages too, after
  # its own, so no Ubuntu tool gets a different version of anything.
  mkdir -p "$(dirname "$SYSTEM_PTH")"
  printf 'import sys; sys.version_info[:2] == (%s) and sys.path.extend(p for p in ("%s", "%s") if p not in sys.path)\n' \
    "${PYVER/./, }" "${ROOT}/current/main/lib/python${PYVER}/site-packages" "${ROOT}/current/cuda12" > "$SYSTEM_PTH"
  cat > "$PROFILE" <<TXT
# Qore Deep Learning Kit: python3, pip and jupyter with PyTorch first, then nvcc. 'qore-dlkit uninstall' removes this.
case ":\$PATH:" in
  *":${ROOT}/current/main/bin:"*) ;;
  *) export PATH="${ROOT}/current/main/bin:/usr/local/cuda-${CUDA}/bin:\$PATH" ;;
esac
TXT
  chmod 0644 "$PROFILE"
  # Terminal windows on the desktop read bash.bashrc, not profile.d.
  if [[ -f "$BASHRC" ]] && ! grep -q '# qore-dlkit$' "$BASHRC"; then
    printf '[ -r %s ] && . %s # qore-dlkit\n' "$PROFILE" "$PROFILE" >> "$BASHRC"
  fi
}

# ----- driver and CUDA -----------------------------------------------------------
add_nvidia_repo() {
  local tag="ubuntu${UBUNTU//./}" k="${WORK}/cuda-keyring.deb"
  # A second entry for the same repository with another key makes apt refuse both.
  if grep -rqsE "^[^#]*cuda/repos/${tag}/" "${APT_DIR}/sources.list.d" "${APT_DIR}/sources.list"; then
    note "NVIDIA's repository is already set up"
  else
    fetch "https://developer.download.nvidia.com/compute/cuda/repos/${tag}/x86_64/cuda-keyring_1.1-1_all.deb" "$k" \
      || die "Could not download NVIDIA's repository key."
    printf '%s  %s\n' "${KEYRING_SHA[$UBUNTU]}" "$k" | sha256sum -c --status || die "NVIDIA's repository key is not the expected file."
    mkdir -p "$BACKUP"; : > "${BACKUP}/repo-added"
    dpkg -i "$k"
  fi
}

# Only files that really point to Lambda's archive, whatever their name.
lambda_files() { grep -rlisE 'lambdalabs|lambda labs|lambda\.ai' "${APT_DIR}/sources.list.d" "${APT_DIR}/preferences.d" || true; }
pinned_branch() { dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 'nvidia-driver-pinning-*' 2>/dev/null | awk '$1 ~ /^.i/ && $2 ~ /^nvidia-driver-pinning-/ {print $2; exit}' || true; }
# In BACKUP/pending while nothing is replaced yet (also after a run that was killed), in BACKUP/replaced afterwards.
set_lambda_aside() {
  local f
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    mkdir -p "${BACKUP}/pending$(dirname "$f")"
    mv -f "$f" "${BACKUP}/pending${f}"
  done < <(lambda_files; if [[ -e "$KEEP_PIN" ]]; then printf '%s\n' "$KEEP_PIN"; fi)
}
restore_apt() {
  local f
  APT_TOUCHED=false
  if [[ -d "${BACKUP}/pending" ]]; then
    while IFS= read -r f; do cp -a "$f" "${f#"${BACKUP}/pending"}"; done < <(find "${BACKUP}/pending" -type f)
    rm -rf "${BACKUP}/pending"
  fi
  if [[ -e "${BACKUP}/pin-before" ]]; then
    f=$(cat "${BACKUP}/pin-before")
    if [[ -z "$f" ]]; then dpkg --purge "nvidia-driver-pinning-${DRIVER}" >/dev/null 2>&1 || true
    elif [[ "$f" != "nvidia-driver-pinning-${DRIVER}" ]]; then apt_get install -y "$f" >/dev/null 2>&1 || true; fi
  fi
  # Left active, NVIDIA's repository could replace the driver at the next Ubuntu update.
  if [[ -e "${BACKUP}/repo-added" ]]; then dpkg --purge cuda-keyring >/dev/null 2>&1 || true; fi
  rm -f "${BACKUP}/pin-before" "${BACKUP}/repo-added"
  apt_get update >/dev/null 2>&1 || true
}
# Stop before the packages changed: put apt back as it was found.
stop_driver() {
  restore_apt
  die "$1 The driver was not changed. Log: ${LOG}"
}

# What has to go (name-), up to the new driver (name=version) or back to Ubuntu's own build (name=version), one per line.
DRIVER_RE='^(nvidia-(driver|dkms|kernel|utils|compute|headless|firmware|open|fabricmanager|prime|settings|persistenced|modprobe|xconfig)|libnvidia-|xserver-xorg-video-nvidia|linux-(modules|objects|signatures)-nvidia|cuda-drivers)'
KEEP_RE='^(libnvidia-(container|egl-)|nvidia-(container|docker))'
LAMBDA_AI_RE='^(lambda-|libaccinj|libthrust|libmagma|nvidia-|libnvidia-|cuda|libcu|libnccl|nccl|libnpp|libnv|python3-(torch|tensorflow|keras|jax|triton|tensorboard|flash-attn|xformers))'
# No early exit in these awks: apt-cache would be cut off in the middle, and pipefail makes that an error.
candidate() { apt-cache policy "$1" | awk '$1 == "Candidate:" && !n++ {print $2}'; }
# NVIDIA publishes NCCL per CUDA version, and apt's own choice is the newest CUDA: take the newest for ours.
nccl_packages() {
  local v
  v=$(apt-cache madison libnccl-dev 2>/dev/null | awk -F' *[|] *' -v c="[+]cuda${CUDA%%.*}[.]" '$2 ~ c && !n++ {print $2}')
  if [[ -n "$v" ]]; then printf 'libnccl2=%s\nlibnccl-dev=%s\n' "$v" "$v"; fi
}
replaced_packages() {
  local name ver bare cand all
  all=$(dpkg-query -W -f='${db:Status-Abbrev} ${binary:Package} ${Version}\n') || return 1
  while read -r name ver; do
    bare="${name%%:*}"
    [[ "$bare" == lambda-* || "$ver" == *lambda* || "$bare" =~ $DRIVER_RE ]] || continue
    if [[ "$ver" == "${DRIVER}".* || "$bare" == "nvidia-driver-pinning-${DRIVER}" ]]; then continue; fi
    if [[ "$bare" == libnccl2 || "$bare" == libnccl-dev ]]; then continue; fi     # nccl_packages sets their version
    cand=$(candidate "$name")
    # The new driver has a package of this name: removing it would contradict installing the driver.
    if [[ "$cand" == "${DRIVER}".* ]]; then printf '%s=%s\n' "$name" "$cand"
    elif [[ "$bare" =~ $DRIVER_RE && ! "$bare" =~ $KEEP_RE ]]; then printf '%s-\n' "$name"
    elif [[ "$bare" != lambda-* && "$ver" != *lambda* ]]; then continue
    elif [[ "$bare" =~ $LAMBDA_AI_RE && ! "$bare" =~ $KEEP_RE ]]; then printf '%s-\n' "$name"
    else
      # An ordinary package that Lambda rebuilt: back to Ubuntu's version. (apt's candidate is never an older version.)
      cand=$(apt-cache madison "$bare" 2>/dev/null | awk -F' *[|] *' '$2 !~ /lambda/ && !n++ {print $2}')
      if [[ -n "$cand" ]]; then printf '%s=%s\n' "$name" "$cand"; else printf '%s-\n' "$name"; fi
    fi
  done < <(awk '$1 ~ /^.i/ {print $2, $3}' <<< "$all")
}

# Never part of replacing a driver. If apt wants one of these gone, nothing is changed.
PROTECT_RE='^(ubuntu-desktop.*|ubuntu-server.*|kubuntu-desktop|xubuntu-desktop|gnome-shell|gnome-session.*|gdm3|sddm|lightdm|xorg|xserver-xorg-core|network-manager|netplan.io|openssh-server|systemd|grub.*|shim-signed|linux-generic.*|linux-image-generic.*|cloud-init|snapd|python3|python3-minimal|libc6|sudo|apt|dpkg|docker-ce.*|docker.io|containerd.*|nvidia-container-toolkit)$'

install_driver() {
  local k kernels old m failed="" txn=() opts sim gone cand v
  say "Installing NVIDIA driver ${DRIVER} and CUDA ${CUDA}"
  kernels=$(printf '%s\n' "$(uname -r)" "$(newest_kernel)" | sed '/^$/d' | sort -u)
  APT_TOUCHED=true
  add_nvidia_repo
  set_lambda_aside
  apt_get update || warn "apt-get update reported errors (often an unrelated repository); continuing."
  mkdir -p "$BACKUP"
  if [[ ! -e "${BACKUP}/pin-before" ]]; then pinned_branch > "${BACKUP}/pin-before"; fi
  # First on its own: apt reads pins when it starts, so it has to be there before the driver is chosen.
  apt_get install -y --allow-change-held-packages "nvidia-driver-pinning-${DRIVER}" || stop_driver "NVIDIA's version pin could not be installed."
  cand=$(candidate "$DRIVER_PKG")
  [[ "$cand" == "${DRIVER}".* ]] || stop_driver "apt offers driver '${cand:-none}' instead of ${DRIVER}. Another file in ${APT_DIR}/preferences.d is in the way."

  old=$(replaced_packages) || stop_driver "dpkg cannot list the installed packages."
  if [[ -n "$old" ]]; then mapfile -t txn <<< "$old"; fi
  # 32-bit programs (Steam, Wine) had driver libraries of their own: they need the matching new ones.
  if [[ " ${txn[*]} " == *":i386- "* && "$(candidate libnvidia-gl:i386)" == "${DRIVER}".* ]]; then txn+=(libnvidia-gl:i386); fi
  txn+=("$DRIVER_PKG" build-essential)
  if has_part cuda; then
    txn+=("cuda-toolkit-${CUDA//./-}")
    while read -r m; do txn+=("$m"); done < <(nccl_packages)
  fi
  for k in $kernels; do
    if [[ ! -e "/lib/modules/${k}/build" ]]; then
      [[ -n "$(apt-cache show "linux-headers-${k}" 2>/dev/null)" ]] || stop_driver "Ubuntu has no headers for kernel ${k}, so the driver cannot be built for it."
      txn+=("linux-headers-${k}")
    fi
  done
  # So that the driver is also built for kernels Ubuntu brings later.
  while read -r m; do txn+=("${m/linux-image/linux-headers}"); done \
    < <(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 'linux-image-generic*' 2>/dev/null | awk '$1 ~ /^.i/ {print $2}' || true)
  if has_nvswitch; then txn+=(nvidia-fabricmanager); fi

  opts=(--purge --allow-downgrades --allow-change-held-packages -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
  if ! has_desktop; then opts+=(--no-install-recommends); fi
  # Lambda's nccl-tools and NVIDIA's libnccl-dev both own /usr/bin/ncclras: never stop half-way over that file.
  if [[ " ${txn[*]} " == *" nccl-tools- "* ]]; then opts+=(-o Dpkg::Options::=--force-overwrite); fi
  sim=$(LC_ALL=C apt_get -s "${opts[@]}" install "${txn[@]}" 2>&1) || { printf '%s\n' "$sim" | tail -n 25; stop_driver "apt cannot install this driver here (see above)."; }
  gone=$(printf '%s\n' "$sim" | awk '/^(Remv|Purg) / {sub(/:.*/, "", $2); print $2}' | grep -E "$PROTECT_RE" || true)
  for k in $kernels; do
    if [[ "$sim" == *"Remv linux-image-${k} "* || "$sim" == *"Purg linux-image-${k} "* ]]; then gone+=" linux-image-${k}"; fi
  done
  [[ -z "${gone//[[:space:]]/}" ]] || stop_driver "apt would also remove: ${gone//$'\n'/ }."
  note "Removing: $(printf '%s\n' "$sim" | grep -cE '^(Remv|Purg) ' || true) package(s). Installing or updating: $(printf '%s\n' "$sim" | grep -c '^Inst ' || true)."

  apt_get -y "${opts[@]}" --download-only install "${txn[@]}" || stop_driver "The driver download failed."
  # Never load the new driver under a running desktop: it can freeze the screen. /run is empty again after the restart.
  if [[ -z "$(loaded_driver)" ]]; then
    mkdir -p "$(dirname "$LOAD_BLOCK")"
    printf 'install nvidia /bin/false\n' > "$LOAD_BLOCK"
  fi
  # From here on the old driver goes: the old apt files are kept for reference, but no longer put back.
  APT_TOUCHED=false
  rm -f "${BACKUP}/pin-before" "${BACKUP}/repo-added"
  if [[ -d "${BACKUP}/pending" ]]; then
    rm -rf "${BACKUP}/replaced"; mv "${BACKUP}/pending" "${BACKUP}/replaced"
    note "The old apt files are kept in ${BACKUP}/replaced"
  fi
  apt_get -y "${opts[@]}" install "${txn[@]}" || die "The driver install stopped part-way. Do not restart yet. Run this again; if it fails again, see ${LOG}"

  for k in $kernels; do
    v=$(modinfo -k "$k" -F version nvidia 2>/dev/null || true)
    if [[ "$v" != "${DRIVER}".* ]]; then
      dkms autoinstall -k "$k" || true
      v=$(modinfo -k "$k" -F version nvidia 2>/dev/null || true)
    fi
    if [[ "$v" == "${DRIVER}".* ]]; then note "Driver ${v} is ready for kernel ${k}"; else failed+=" ${k}"; fi
  done
  [[ -z "$failed" ]] || die "The NVIDIA driver did not build for kernel${failed}. The reason is in /var/lib/dkms/nvidia/*/build/make.log. If another kernel was reported as ready above, start that one: choose 'Advanced options for Ubuntu' in the start menu."
  if has_nvswitch; then systemctl enable nvidia-fabricmanager || warn "Fabric Manager could not be enabled."; fi
}

# --driver=keep: only nvcc and the CUDA headers, and Docker's GPU part if chosen.
install_cuda_only() {
  local pkgs=()
  if [[ -d "${BACKUP}/pending" ]]; then restore_apt; fi     # left by a full install that was killed
  if ! has_part cuda && ! has_part docker; then return 0; fi
  say "Installing what was chosen besides the Python packages (the driver stays)"
  add_nvidia_repo
  if [[ -e "${BACKUP}/repo-added" || -e "$KEEP_PIN" ]]; then
    # The repository is only here for CUDA and Docker's GPU part: it must never replace the driver that was to be kept.
    # nvidia-con* (the container toolkit) is the one NVIDIA package name that may come from it.
    printf 'Package: /^(lib)?nvidia-([^c]|c[^o]|co[^n])/ xserver-xorg-video-nvidia* cuda-drivers*\nPin: origin developer.download.nvidia.com\nPin-Priority: -1\n' > "$KEEP_PIN"
    rm -f "${BACKUP}/repo-added"
  fi
  apt_get update || warn "apt-get update reported errors (often an unrelated repository); continuing."
  if has_part cuda; then
    mapfile -t pkgs < <(printf 'cuda-toolkit-%s\nbuild-essential\n' "${CUDA//./-}"; nccl_packages)
    apt_get install -y --no-install-recommends --no-remove --allow-downgrades "${pkgs[@]}" || die "CUDA could not be installed. Log: ${LOG}"
  fi
}

# Last, once the stack is in place: a Docker problem must not leave the rest half set up. The reason goes to DOCKER_PROBLEM.
# Docker itself only when there is none (Docker's own docker-ce counts), and NVIDIA's part that hands it the GPUs.
setup_docker() {
  local pkgs=() rt
  if ! has_part docker; then return 0; fi
  say "Setting up Docker for the GPUs"
  if ! have docker; then pkgs+=(docker.io); fi
  pkgs+=(nvidia-container-toolkit)
  apt_get install -y --no-install-recommends --no-remove "${pkgs[@]}" || { DOCKER_PROBLEM="Docker or NVIDIA's part for it could not be installed."; return 0; }
  # Snap, rootless and Podman's docker command are not this service and keep their settings elsewhere.
  if ! systemctl cat docker.service >/dev/null 2>&1; then
    DOCKER_PROBLEM="This Docker is not the system service (Snap, rootless, Podman, or no systemd). NVIDIA's guide covers it: https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html"
    return 0
  fi
  # Switched off (for example in favour of rootless Docker): not started behind the owner's back.
  if ! systemctl is-active --quiet docker; then DOCKER_PROBLEM="Docker's system service is not running. Start it (sudo systemctl start docker) and run this again."; return 0; fi
  rt=$(timeout 30 docker info --format '{{json .Runtimes}}' 2>/dev/null || true)
  if [[ "$rt" != *'"nvidia"'* ]]; then    # already set up: no restart, running containers keep running
    { nvidia-ctk runtime configure --runtime=docker && systemctl restart docker; } || { DOCKER_PROBLEM="Docker could not be set up for the GPUs."; return 0; }
    rt=$(timeout 30 docker info --format '{{json .Runtimes}}' 2>/dev/null || true)
    [[ "$rt" == *'"nvidia"'* ]] || { DOCKER_PROBLEM="Docker was set up for the GPUs but does not list them after its restart."; return 0; }
  fi
  note "Docker can use the GPUs: docker run --gpus all ...  (without sudo: sudo usermod -aG docker ${SUDO_USER:-\$USER}, then log in again)"
}

# Secure Boot loads only signed drivers. DKMS signed ours with this computer's own key; the owner has to approve that key once.
approve_key() {
  if ! secure_boot_on || [[ ! -f "$MOK" ]]; then return 0; fi
  if [[ "$(mokutil --test-key "$MOK" 2>&1 || true)" == *"already enrolled"* ]]; then return 0; fi
  say "Secure Boot is on: approve the driver's key"
  if ! $ASSUME_YES && { exec 4<>/dev/tty; } 2>/dev/null; then
    printf '    Choose a password (8 characters or more). You type it once, after the restart.\n' >&4
    mokutil --import "$MOK" <&4 >&4 2>&4 || warn "The key was not registered. Do it later with: sudo mokutil --import ${MOK}"
    exec 4>&-
  else
    warn "Before the restart, run: sudo mokutil --import ${MOK}"
  fi
  note "After the restart a blue screen appears. Choose: Enroll MOK, Continue, Yes, type the password, Reboot."
  note "If you miss it, the NVIDIA driver does not load. Turning Secure Boot off in the BIOS also works."
}

# ----- proving it ------------------------------------------------------------------
# One line per GPU. The link width is compared with what the card and slot allow; the generation is not, because it drops
# when the GPU is idle.
gpu_summary() {
  local q i name mem gen w wmax
  have nvidia-smi || return 0
  q=$(timeout 30 nvidia-smi --query-gpu=index,name,memory.total,pcie.link.gen.max,pcie.link.width.current,pcie.link.width.max \
        --format=csv,noheader,nounits 2>/dev/null | sed 's/, */,/g' || true)
  while IFS=, read -r i name mem gen w wmax; do
    [[ "$i" =~ ^[0-9]+$ ]] || continue
    if [[ "$mem" =~ ^[0-9]+$ ]]; then mem="$(( (mem + 512) / 1024 )) GB"; fi
    note "GPU ${i}: ${name}, ${mem}, PCIe gen ${gen} x${w}"
    if [[ "$w" =~ ^[0-9]+$ && "$wmax" =~ ^[0-9]+$ ]] && (( w < wmax )); then
      note "NOTE  GPU ${i} runs at PCIe x${w}; it can use x${wmax}. Normal when cards share the slots' lanes; otherwise check the slot or riser."
    fi
  done <<< "$q"
  return 0
}

check_release() {   # <release>
  local d="${ROOT}/$1" rc=0 g tf_gpu=1 tf_rc=0
  multi_failed() {   # <exit status of the multi-GPU test>
    if (( $1 == 124 || $1 == 137 )); then note "FAIL  GPUs together: no answer within 3 minutes - the GPUs cannot talk to each other. On servers, check the IOMMU and PCIe ACS settings in the BIOS."
    elif (( $1 != 1 )); then note "FAIL  GPUs together: the test stopped (exit status $1)."; fi
    if $INSTALLING; then GPUS_APART=true; else rc=1; fi
  }
  [[ -x "${d}/main/bin/python" ]] || die "Qore Deep Learning Kit is not installed. Run the install link first."
  say "Testing the GPUs (release $1)"
  if [[ -z "$(loaded_driver)" ]]; then
    if [[ -z "$(gpu_ids)" ]]; then die "No NVIDIA GPU was found. Check that the card is seated and its power cables are connected."; fi
    if secure_boot_on; then warn "Secure Boot is on. If you missed the blue 'Enroll MOK' screen, run: sudo mokutil --import ${MOK}   then restart."; fi
    die "The NVIDIA driver is not loaded. If you have just installed it, restart the computer and run: qore-dlkit check"
  fi
  if [[ "$(loaded_driver)" != "$(modinfo -F version nvidia 2>/dev/null || true)" ]]; then
    die "A new NVIDIA driver is installed but the old one is still running. Restart the computer and run: qore-dlkit check"
  fi
  note "Driver $(loaded_driver), kernel $(uname -r)"
  gpu_summary
  # Every GPU is tested, whatever CUDA_VISIBLE_DEVICES the user's shell has.
  env -u CUDA_VISIBLE_DEVICES PARTS="$PARTS" GPUS_ON_BUS="$(gpu_ids | grep -c . || true)" XLA_PYTHON_CLIENT_PREALLOCATE=false "${d}/main/bin/python" -s - <<'PY' || rc=1
import os, sys
bad = 0
def check(name, fn):
    global bad
    try: print(f"    PASS  {name}: {fn()}")
    except Exception as e:
        bad += 1
        print(f"    FAIL  {name}: {type(e).__name__}: {str(e)[:400]}")
parts, bus = os.environ["PARTS"].split(), int(os.environ["GPUS_ON_BUS"])
def count():
    if "pytorch" in parts:
        import torch
        n, how = torch.cuda.device_count(), f"PyTorch {torch.__version__}, CUDA {torch.version.cuda}"
    else:
        import pynvml
        pynvml.nvmlInit(); n, how = pynvml.nvmlDeviceGetCount(), f"driver {pynvml.nvmlSystemGetDriverVersion()}"
    if n == 0 or n < bus: raise RuntimeError(f"only {n} of {bus} GPU(s) answer")
    return f"{n} GPU(s), {how}"
check("GPUs", count)
def train(i):
    d = torch.device(f"cuda:{i}")
    torch.manual_seed(0)
    a, b = torch.randn(512, 512), torch.randn(512, 512)
    if ((a @ b) - (a.to(d) @ b.to(d)).cpu()).abs().max().item() > 1e-2: raise RuntimeError("the GPU calculated a wrong result")
    # A convolution uses cuDNN, the part that breaks first when versions are mixed.
    net = torch.nn.Sequential(torch.nn.Conv2d(3, 16, 3), torch.nn.ReLU(), torch.nn.Flatten(), torch.nn.Linear(16 * 30 * 30, 10)).to(d)
    opt = torch.optim.Adam(net.parameters(), lr=1e-3)
    x, y = torch.randn(64, 3, 32, 32, device=d), torch.randint(0, 10, (64,), device=d)
    first = None
    for _ in range(30):
        opt.zero_grad(); loss = torch.nn.functional.cross_entropy(net(x), y); loss.backward(); opt.step()
        first = loss.item() if first is None else first
    if not loss.item() < first: raise RuntimeError(f"training does not learn ({first:.3f} -> {loss.item():.3f})")
    return f"{torch.cuda.get_device_name(i)} trains (loss {first:.2f} -> {loss.item():.2f})"
if "pytorch" in parts:
    import torch
    for i in range(torch.cuda.device_count()): check(f"PyTorch, GPU {i}", lambda: train(i))
def jax_check():
    import jax, jax.numpy as jnp
    g = [d for d in jax.devices() if d.platform == "gpu"]
    if not g: raise RuntimeError("JAX does not see the GPU")
    x = jax.device_put(jnp.ones((512, 512)), g[0])
    if float((x @ x)[0, 0]) != 512.0: raise RuntimeError("wrong result")
    return f"JAX {jax.__version__}, {len(g)} GPU(s)"
if "jax" in parts: check("JAX", jax_check)
sys.exit(1 if bad else 0)
PY
  # Several GPUs: they must also work together. A hang here (often the IOMMU or PCIe ACS setting on servers) is a FAIL, not a stuck check.
  # During an install it is a warning: the kit works on each GPU, and a BIOS setting must not lock anyone out of it.
  if has_part pytorch && (( $(gpu_ids | grep -c . || true) > 1 )); then
    if have nvidia-smi; then
      note "How the GPUs are connected (nvidia-smi topo -m):"
      { timeout 30 nvidia-smi topo -m 2>/dev/null | sed -n '1,/^[[:space:]]*$/p' | sed 's/^/      /'; } || true
    fi
    timeout --foreground -k 10 180 env -u CUDA_VISIBLE_DEVICES "${d}/main/bin/python" -u -s - <<'PY' || multi_failed $?
import sys, time, torch
n, bad = torch.cuda.device_count(), 0
if n < 2:
    print(f"    NOTE  GPUs together: not tested, PyTorch sees {n} GPU(s)"); sys.exit(0)
def check(name, fn):
    global bad
    try: print(f"    PASS  {name}: {fn()}")
    except Exception as e:
        bad += 1
        print(f"    FAIL  {name}: {type(e).__name__}: {str(e)[:400]}")
def sync():
    for i in range(n): torch.cuda.synchronize(i)
def copies():
    pairs = [(i, j) for i in range(n) for j in range(n) if i != j]
    x = [torch.arange(1 << 20, dtype=torch.float32, device=f"cuda:{i}") for i in range(n)]
    for i, j in pairs:
        if not torch.equal(x[i].to(f"cuda:{j}").cpu(), x[i].cpu()): raise RuntimeError(f"GPU {i} to GPU {j} gave wrong data")
    direct = sum(torch.cuda.can_device_access_peer(i, j) for i, j in pairs)
    return f"all {len(pairs)} pairs correct; direct (peer-to-peer) on {direct} of {len(pairs)}"
def all_reduce():
    from torch.cuda import nccl
    size = 1 << 24
    t = [torch.full((size,), float(i + 1), device=f"cuda:{i}") for i in range(n)]
    if not nccl.is_available(t): raise RuntimeError("PyTorch cannot use NCCL with these GPUs")
    nccl.all_reduce(t); sync()
    want = n * (n + 1) / 2
    for i in range(n):
        if not bool((t[i] == want).all()): raise RuntimeError(f"GPU {i} has the wrong sum")
    w = [torch.zeros(size, device=f"cuda:{i}") for i in range(n)]
    nccl.all_reduce(w); sync(); start = time.perf_counter()
    for _ in range(5): nccl.all_reduce(w)
    sync(); s = (time.perf_counter() - start) / 5
    return f"correct across {n} GPUs (rough speed: {2 * (n - 1) / n * size * 4 / s / 1e9:.1f} GB/s)"
check("GPU-to-GPU copies", copies)
check("NCCL all-reduce", all_reduce)
sys.exit(1 if bad else 0)
PY
  fi
  # Google's build has code for GTX 10 to RTX 40 and Hopper. On other cards it runs on the processor, which is not a fault.
  for g in $(gpu_ids); do
    if (( 16#$g < 16#1b00 || 16#$g >= 16#2900 )); then tf_gpu=0; fi
  done
  if has_part tensorflow; then env -u CUDA_VISIBLE_DEVICES TF_GPU="$tf_gpu" TF_CPP_MIN_LOG_LEVEL=3 "${d}/main/bin/python" -s - <<'PY' || tf_rc=$?
import os, sys
expected = os.environ["TF_GPU"] == "1"
def processor_only():
    print(f"    NOTE  TensorFlow {tf.__version__} runs on the processor: Google's build does not support this GPU"); sys.exit(2)
tf = None
try:
    import tensorflow as tf
    g = tf.config.list_physical_devices("GPU")
    if g:
        with tf.device("/GPU:0"):
            x = tf.ones((512, 512))
            if float(tf.linalg.matmul(x, x)[0, 0]) != 512.0: raise RuntimeError("wrong result")
except Exception as e:
    if tf and not expected: processor_only()
    print(f"    FAIL  TensorFlow: {type(e).__name__}: {str(e)[:400]}"); sys.exit(1)
if g: print(f"    PASS  TensorFlow {tf.__version__}: {len(g)} GPU(s)")
elif expected: print(f"    FAIL  TensorFlow {tf.__version__} does not see the GPU"); sys.exit(1)
else: processor_only()
PY
  fi
  if has_part docker; then
    g=$(timeout 30 docker info --format '{{json .Runtimes}}' 2>/dev/null || true)
    if [[ -z "$g" ]] && ! (( EUID == 0 )) && have docker; then note "NOTE  Docker: not tested; that needs sudo or the docker group:  sudo qore-dlkit check"
    elif [[ -z "$g" ]]; then note "FAIL  Docker: not running or not installed. Run the install link again with --docker."; rc=1
    elif [[ "$g" == *'"nvidia"'* ]]; then note "PASS  Docker: set up to use the GPUs"
    else note "FAIL  Docker: not set up for the GPUs. Run the install link again with --docker."; rc=1; fi
  fi
  if (( rc != 0 || (tf_rc != 0 && tf_rc != 2) )); then rc=1; say "FAILED - see the FAIL lines above."
  elif $GPUS_APART; then say "Each GPU works, but they do not work together yet (see the FAIL lines above). Fix that before multi-GPU training, then run: qore-dlkit check"
  elif (( tf_rc == 2 )); then say "PASS. TensorFlow works, on the processor only."
  else say "PASS - this computer is ready."; fi
  return "$rc"
}

# ----- commands ----------------------------------------------------------------------
do_install() {
  WORK=$(mktemp -d "${ROOT}/tmp.XXXXXX")
  trap cleanup EXIT
  [[ -n "$ACCEPTED" ]] || die "The licences were not accepted."
  printf 'Licences accepted %s (%s):\n  %s\n' "$(date -Is)" "$ACCEPTED" "$TERMS"
  say "Installing the basics"
  apt_get update || warn "apt-get update reported errors (often an unrelated repository); continuing."
  apt_get install -y ca-certificates curl python3-venv
  if secure_boot_on; then apt_get install -y shim-signed mokutil openssl; fi
  # The long download first: if it fails, the working driver is still there.
  install_python
  if [[ -n "$DRIVER_PKG" ]]; then install_driver; else install_cuda_only; fi
  printf '%s\n' "$PARTS" > "${ROOT}/${QORE_RELEASE}/.parts"
  # Testable now only when the driver that runs is exactly the one on the disk. Docker is tested once it is set up.
  local now=false
  if [[ "$(loaded_driver)" == "${DRIVER}".* && "$(loaded_driver)" == "$(modinfo -F version nvidia 2>/dev/null || true)" ]]; then
    now=true
    INSTALLING=true
    if ! PARTS="${PARTS/docker/}" check_release "$QORE_RELEASE"; then
      if $REPAIR; then die "The test failed. Log: ${LOG}"; fi
      die "The test failed, so the Python set in use was not changed. Log: ${LOG}"
    fi
  fi
  activate "$QORE_RELEASE"
  install_commands
  setup_docker
  if $GPUS_APART; then warn "The GPUs do not work together yet (see the FAIL lines above). Fix that before multi-GPU training, then run: qore-dlkit check"; fi
  if $now; then note "Open a new terminal and type python3."
  else
    approve_key
    say "Qore Deep Learning Kit ${QORE_RELEASE} is installed. Now:"
    note "1. Restart the computer:  sudo reboot"
    note "2. Then test it:          qore-dlkit check"
  fi
  [[ -z "$DOCKER_PROBLEM" ]] || die "Qore Deep Learning Kit is installed, but Docker was not set up for the GPUs: ${DOCKER_PROBLEM} Log: ${LOG}"
}

do_rollback() {
  local p
  [[ -L "${ROOT}/previous" ]] || die "There is no earlier release to go back to."
  p=$(readlink "${ROOT}/previous")
  [[ -e "${ROOT}/${p}/.complete" ]] || die "The earlier release ${p} is no longer complete."
  activate "$p"
  say "Now using Qore Deep Learning Kit ${p}. Running 'qore-dlkit rollback' again switches back."
}

do_uninstall() {
  unlink_cuda_tools
  rm -rf "$ROOT" "$PROFILE" "$SYSTEM_PTH"
  if [[ -f "$BASHRC" ]]; then sed -i '/# qore-dlkit$/d' "$BASHRC"; fi
  rm -f "$COMMAND"
  say "Qore Deep Learning Kit was removed. The NVIDIA driver, CUDA, Docker and NVIDIA's apt repository are still there."
  note "To remove those too: sudo apt purge nvidia-open 'nvidia-driver-*' 'cuda-*' && sudo apt autoremove --purge"
}

main() {
  local cmd="" a p
  for a in "$@"; do
    case "$a" in
      --yes) ASSUME_YES=true ;;
      --repair) REPAIR=true ;;
      --driver=*) WANT_DRIVER="${a#*=}" ;;
      --docker) ADD_PARTS+=" docker" ;;
      --all) ADD_PARTS+=" cuda pytorch tensorflow jax" ;;
      --skip=*)
        a="${a#*=}"
        for p in ${a//,/ }; do
          [[ " cuda pytorch tensorflow jax docker " == *" $p "* ]] || die "--skip takes cuda, pytorch, tensorflow, jax or docker, separated by commas. Nothing was changed."
          SKIP_PARTS+=" $p"
        done ;;
      -h|--help) usage; exit 0 ;;
      -*) die "Unknown option: ${a} (try --help)" ;;
      *) [[ -z "$cmd" ]] || die "One command at a time (try --help)"; cmd="$a" ;;
    esac
  done
  # The installed command without a command only explains itself; the install link installs.
  if [[ -z "$cmd" ]]; then if [[ "$(basename "${SELF:-x}")" == qore-dlkit ]]; then usage; exit 0; fi; cmd=install; fi
  case "$cmd" in
    check)
      a=$(readlink "${ROOT}/current" 2>/dev/null || printf none)
      if [[ -e "${ROOT}/${a}/.parts" ]]; then PARTS=$(cat "${ROOT}/${a}/.parts"); fi
      check_release "$a"; exit ;;
    install|rollback|uninstall) ;;
    *) die "Unknown command: ${cmd} (try --help)" ;;
  esac
  become_root "$@"
  exec 9> /run/qore-dlkit.lock
  flock -n 9 || die "Qore Deep Learning Kit is already running in another window."
  rm -rf "${ROOT}"/tmp.*           # left by a run that was killed
  if [[ "$SELF" == /tmp/qore-dlkit.* ]]; then trap 'rm -f "$SELF"' EXIT; fi
  if [[ "$cmd" == install ]]; then
    check_system
    confirm
    # A lost SSH connection must not stop apt half-way; Ctrl-C reaches the install, not the log.
    trap '' HUP
    do_install 2>&1 | tee -ia "$LOG"
  else "do_${cmd}"; fi
}

main "$@"
