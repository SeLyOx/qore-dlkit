# Third-party software

The Qore Deep Learning Kit repository contains only its own installer, documents and version lists (package names, versions and
checksums). It contains no third-party files. When you run the installer, your computer downloads the parts below from
their makers, and each comes under its own licence, which you accept by installing it. Versions: see `locks/` and
`install-qore-dlkit.sh`. This list is informative; the licence that comes with each package is the one that applies.

## From NVIDIA (proprietary unless stated)

| Part | Comes from | Licence |
|---|---|---|
| NVIDIA driver 620 / 580 (user-space parts) | NVIDIA CUDA apt repository | https://www.nvidia.com/en-us/drivers/nvidia-license/ |
| NVIDIA open kernel module | NVIDIA CUDA apt repository, built on your computer | MIT / GPLv2 - https://github.com/NVIDIA/open-gpu-kernel-modules/blob/main/COPYING |
| CUDA Toolkit, CUDA libraries (cuBLAS, cuFFT, cuRAND, cuSOLVER, cuSPARSE, cuFile, CUPTI, NVRTC, nvJitLink, NVVM, nvcc, CCCL, runtime) | NVIDIA CUDA apt repository; PyPI (`nvidia-*`) | https://docs.nvidia.com/cuda/eula/index.html |
| cuDNN | PyPI (`nvidia-cudnn-cu12`, `nvidia-cudnn-cu13`) | https://docs.nvidia.com/deeplearning/cudnn/latest/reference/eula.html |
| NCCL | NVIDIA CUDA apt repository; PyPI (`nvidia-nccl-*`) | https://docs.nvidia.com/deeplearning/nccl/sla/index.html |
| cuSPARSELt | PyPI (`nvidia-cusparselt-*`) | https://docs.nvidia.com/cuda/cusparselt/license.html |
| NVSHMEM | PyPI (`nvidia-nvshmem-*`) | https://docs.nvidia.com/nvshmem/api/sla.html |
| Driver version pin, Fabric Manager (NVSwitch only) | NVIDIA CUDA apt repository | see the package's /usr/share/doc/<package>/copyright |
| NVIDIA Container Toolkit (with --docker) | NVIDIA CUDA apt repository | Apache-2.0 - https://github.com/NVIDIA/nvidia-container-toolkit/blob/main/LICENSE |
| cuda-python (cuda-bindings, cuda-pathfinder) | PyPI | Apache-2.0 - https://github.com/NVIDIA/cuda-python |
| nvidia-ml-py (pynvml) | PyPI | BSD - https://pypi.org/project/nvidia-ml-py/ |

NVIDIA's software is subject to US export laws. GeForce and Titan driver software is not licensed for data-centre use
(NVIDIA Driver License Agreement, section 2.8).

## Open source

| Part | Comes from | Licence |
|---|---|---|
| PyTorch, torchvision, torchaudio | download.pytorch.org, PyPI | BSD-3-Clause - https://github.com/pytorch/pytorch/blob/main/LICENSE |
| Triton | PyPI | MIT - https://github.com/triton-lang/triton/blob/main/LICENSE |
| TensorFlow, TensorBoard | PyPI | Apache-2.0 - https://github.com/tensorflow/tensorflow/blob/master/LICENSE |
| Keras | PyPI | Apache-2.0 - https://github.com/keras-team/keras/blob/master/LICENSE |
| JAX, jaxlib, JAX CUDA plugins | PyPI | Apache-2.0 - https://github.com/jax-ml/jax/blob/main/LICENSE |
| JupyterLab and Jupyter packages | PyPI | BSD-3-Clause - https://github.com/jupyterlab/jupyterlab/blob/main/LICENSE |
| NumPy, pandas, SciPy, scikit-learn, Matplotlib and the other Python packages in `locks/` | PyPI | permissive (BSD, MIT, Apache-2.0, PSF, ISC); certifi and fqdn are MPL-2.0 - see each package on https://pypi.org |
| Docker (docker.io) | Ubuntu archive | Apache-2.0 - https://github.com/moby/moby/blob/master/LICENSE |
| Ubuntu packages (build-essential, kernel headers, python3-venv, curl, ...) | Ubuntu archive | see /usr/share/doc/<package>/copyright |

Qore Deep Learning Kit is not made, endorsed or supported by any of the makers above.
