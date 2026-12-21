#!/usr/bin/env bash
# Maintainer: choose the versions here, then run this to write locks/*.txt and their sha256 into the installer.  Needs uv.
#   main-<set>.txt    everything that belongs in the Python environment
#   cuda12-<set>.txt  TensorFlow and the CUDA 12 libraries it is built for, kept in a folder of their own: NVIDIA's CUDA 12
#                     and CUDA 13 packages of cuDNN, NCCL and NVSHMEM write the same files
set -euo pipefail
cd "$(dirname "$0")/.."
TF=tensorflow==2.22.0
COMMON=(keras triton jupyterlab ipykernel numpy pandas scikit-learn matplotlib tensorboard nvidia-ml-py)
# set | Python | PyTorch build | PyTorch | JAX | extra for the CUDA 12 folder
SETS=(
  "py3.10|3.10|cu132|torch==2.14.1|jax|jax[cuda12]"
  "py3.12|3.12|cu132|torch==2.15.0|jax[cuda13]|"
  "py3.14|3.14|cu132|torch==2.15.0|jax[cuda13]|"
  "old-py3.10|3.10|cu126|torch==2.14.1|jax[cuda12]|"
  "old-py3.12|3.12|cu126|torch==2.14.1|jax[cuda12]|"
)
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
blocks() { awk -v re="$1" -v keep="$2" '/^[a-z0-9]/ {on = (($0 ~ re) == keep)} on' "$3"; }   # whole packages with their hashes
for row in "${SETS[@]}"; do
  IFS='|' read -r set py build torch jax extra <<< "$row"
  resolve() {
    uv pip compile "$1" -o "$2" "${@:3}" --python-version "$py" --python-platform x86_64-manylinux_2_28 --no-annotate --no-header --upgrade -q \
      --extra-index-url "https://download.pytorch.org/whl/${build}" --index-strategy unsafe-best-match --only-binary :all: --generate-hashes
  }
  # Resolved together with TensorFlow, so that the shared packages (NumPy, protobuf, ...) suit both.
  printf '%s\n' "${torch}+${build}" torchvision torchaudio "$jax" "$TF" "${COMMON[@]}" > "$w/main.in"
  resolve "$w/main.in" "$w/main.txt"
  blocks '^tensorflow==' 0 "$w/main.txt" > "locks/main-${set}.txt"
  blocks '^nvidia-' 0 "$w/main.txt" | sed -nE 's/^([a-z0-9][^ ]*==[^ ]*).*/\1/p' > "$w/same.txt"
  printf '%s\n' "${TF/tensorflow/tensorflow[and-cuda]}" $extra > "$w/cuda12.in"
  resolve "$w/cuda12.in" "$w/cuda12.txt" -c "$w/same.txt"
  blocks '^(tensorflow|nvidia-[a-z0-9-]*|jax-cuda12-[a-z]*)==' 1 "$w/cuda12.txt" > "locks/cuda12-${set}.txt"
  for n in "main-${set}" "cuda12-${set}"; do
    sha=$(sha256sum "locks/${n}.txt" | cut -d' ' -f1)
    sed -i "s/^  \[${n}\]=.*/  [${n}]=${sha}/" install-qore-dlkit.sh
    grep -q "\[${n}\]=${sha}" install-qore-dlkit.sh || { echo "install-qore-dlkit.sh has no line for ${n}" >&2; exit 1; }
  done
  echo "${set}: $(grep -hE '^(torch|tensorflow|jax|numpy|keras)==' locks/{main,cuda12}-"${set}".txt | tr -d '\\' | tr '\n' ' ')"
done
