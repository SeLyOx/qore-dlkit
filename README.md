<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
    <img src="assets/logo-light.svg" alt="Qore Deep Learning Kit" width="340">
  </picture>
</p>

<h1 align="center">Qore Deep Learning Kit: NVIDIA driver, CUDA, PyTorch, TensorFlow and JAX installer for Ubuntu</h1>

<p align="center">
  <a href="https://github.com/SeLyOx/qore-dlkit/stargazers"><img src="https://img.shields.io/github/stars/SeLyOx/qore-dlkit?style=social" alt="GitHub stars"></a>
  <a href="https://github.com/SeLyOx/qore-dlkit/actions/workflows/tests.yml"><img src="https://github.com/SeLyOx/qore-dlkit/actions/workflows/tests.yml/badge.svg" alt="Tests"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <a href="CHANGELOG.md"><img src="https://img.shields.io/badge/release-2026.12.1%20pre--release-orange" alt="Release: 2026.12.1 pre-release"></a>
  <a href="#install"><img src="https://img.shields.io/badge/Ubuntu-22.04%20%7C%2024.04%20%7C%2026.04-blue" alt="Ubuntu: 22.04, 24.04, 26.04"></a>
  <a href="#good-to-know"><img src="https://img.shields.io/badge/tested%20on-RTX%20PRO%202000%20Blackwell-brightgreen" alt="Tested on: RTX PRO 2000 Blackwell"></a>
</p>

Qore Deep Learning Kit sets up an Ubuntu computer for deep learning. It looks at the GPU, picks the driver and versions that fit, installs
them from their makers' own repositories, and gives you a command to prove that every GPU works. It can take the place of Lambda
Stack on a computer that already has it.

Website, with the versions for your GPU and Ubuntu: https://selyox.github.io/qore-dlkit/

> **Pre-release.** 2026.12 has passed `qore-dlkit check` on one real computer so far: an NVIDIA RTX PRO 2000 Blackwell with
> Ubuntu 24.04, kernel 7.0 and driver 620. Other cards and Ubuntu versions have only been through the automated tests. It replaces
> the NVIDIA driver, so use a computer you can reinstall.

**Safe by design**

- Before changing anything, it asks apt what would happen, and stops if your desktop, network, kernel or Docker would be
  removed.
- If it stops early or you press Ctrl-C, apt is put back as it was.
- Your kernel is not changed.
- The Lambda Stack files it replaces are kept in `/var/backups/qore-dlkit`.
- `qore-dlkit rollback` returns to the previous Python packages; `qore-dlkit uninstall` removes them.

## Install

You need an x86_64 computer with an NVIDIA GPU, Ubuntu 22.04, 24.04 or 26.04, and 30 GB free. Desktops and servers both work, with
or without Secure Boot.

```bash
wget -nv -O- https://raw.githubusercontent.com/SeLyOx/qore-dlkit/main/install-qore-dlkit.sh | bash
```

Or from a copy of this repository:

```bash
sudo bash install-qore-dlkit.sh
```

A screen asks which parts you want. The NVIDIA driver is always installed.

```
 [x] CUDA 13.3, to build GPU programs (nvcc)
 [x] PyTorch
 [x] TensorFlow and Keras
 [x] JAX
 [ ] Docker, set up to use the GPUs
```

Restart, then test every GPU:

```bash
qore-dlkit check
```

**If it works for you, please [star the repository](https://github.com/SeLyOx/qore-dlkit) (top right). It helps others find it.**

## What you get

Release 2026.12:

| | RTX 20 series and newer | GTX 900, GTX 10, Titan V |
|---|---|---|
| Ubuntu | 22.04, 24.04, 26.04 | 22.04, 24.04 |
| NVIDIA driver | 620 | 580, the last one for these cards |
| CUDA toolkit | 13.3 | 12.6 |
| PyTorch | 2.15.0 | 2.14.1 |
| TensorFlow | 2.22.0 | 2.22.0 |
| JAX | 0.12.1 | 0.12.1 |

Both drivers are NVIDIA long-term support branches. Ubuntu 22.04 gets PyTorch 2.14.1 and JAX 0.6.2, the newest for its Python 3.10.

JupyterLab, Keras, Triton, NumPy, pandas, scikit-learn, Matplotlib, TensorBoard, `pynvml` and the NCCL developer files are included.
Exact Python versions are in [`locks/`](locks).

### What's included

- **Multi-GPU:** NCCL, and on NVSwitch servers (HGX / DGX) NVIDIA Fabric Manager, installed and turned on automatically.
  `qore-dlkit check` trains on every GPU and, with several GPUs, tests that they work together (NCCL all-reduce and
  GPU-to-GPU copies). Tested so far on a single-GPU computer only.
- **cuDNN, NCCL and NVIDIA's other CUDA libraries,** in the versions each framework was built with.
- **Docker with GPU support** (NVIDIA Container Toolkit): optional, with `--docker` or the choice screen.
- **Updates:** the driver stays on NVIDIA's long-term 620 branch (580 for older cards) and gets NVIDIA's fixes through
  `sudo apt upgrade`. New framework versions come with each kit release: run the install command again. The new set is
  installed beside the old one, and `qore-dlkit rollback` goes back.
- **Only official sources:** NVIDIA's CUDA apt repository, Ubuntu's archive, PyPI and download.pytorch.org. No third-party
  apt repository.

## Use

Open a new terminal. `python3`, `pip` and `jupyter lab` are ready.

| Command | What it does |
|---|---|
| `qore-dlkit check` | Tests what was installed, with a short training run on every GPU. It is not a stress test |
| `qore-dlkit rollback` | Goes back to the previous Python packages. The driver stays |
| `qore-dlkit uninstall` | Removes the Python packages and commands. The driver, CUDA and Docker stay |

To update, run the installer again.

Need other versions for one project, for example an older PyTorch? Give that project its own environment, and the kit's
set stays as it is:

```bash
python3 -m venv ~/myproject/.venv
source ~/myproject/.venv/bin/activate
pip install torch==2.9.1 --index-url https://download.pytorch.org/whl/cu130
```

### Options

With the one-line install, options go after `bash -s --`, for example `... | bash -s -- --driver=keep`.

| Option | Meaning |
|---|---|
| `--driver=580`, `595`, `620` | Choose the driver yourself |
| `--driver=keep` | Keep the driver that is running (580 or newer) |
| `--docker` | Also Docker, set up to use the GPUs (`docker run --gpus all ...`) |
| `--skip=cuda,pytorch,tensorflow,jax,docker` | Leave out any of these parts |
| `--all` | CUDA, PyTorch, TensorFlow and JAX again, after an earlier `--skip` |
| `--repair` | Install the Python packages again |
| `--yes` | No questions and no choice screen. This accepts NVIDIA's licences |

Running the installer again keeps the parts chosen last time; the screen and the options above change them. A different choice of
PyTorch, TensorFlow or JAX installs the Python packages again, with only what was chosen.

## Moving from Lambda Stack

Run the installer. It removes Lambda Stack and its driver and installs this set in their place. Scripts that you start with
`python3 train.py` use the new set, and so do `sudo`, services and scheduled jobs.

Compared on 21 December 2026, from Lambda's public [installer](https://lambda.com/install-lambda-stack.sh) and
[package repository](http://archive.lambdalabs.com/ubuntu/dists/noble/Release). Lambda may have updated since; check their site.

| | Lambda Stack | Qore Deep Learning Kit 2026.12 |
|---|---|---|
| NVIDIA driver installed | 570 | 620, or 580 for older cards |
| PyTorch | 2.7.0 | 2.15.0 |
| TensorFlow | 2.19.0 | 2.22.0 |
| Ubuntu 26.04 packages | none | yes |
| Last package update | 31 December 2025 | December 2026 |
| How updates arrive | `sudo apt dist-upgrade` from Lambda's repository | driver: `sudo apt upgrade`; frameworks: run the install command again |
| Undo an update | - | `qore-dlkit rollback` |

## Good to know

- An existing NVIDIA driver and Lambda Stack are **replaced**. The installer first asks apt what would happen, and stops if your
  desktop, network, kernel or Docker would be removed. If it stops before replacing anything, or you press Ctrl-C, apt is put back
  as it was.
- Your kernel is not changed. The driver is rebuilt by itself when Ubuntu brings a new one. If it cannot be built for a kernel,
  the install says so and names the kernels that work.
- With Secure Boot on, you choose a password and confirm it once on a blue screen after the restart.
- TensorFlow on RTX 50 / Blackwell cards uses the GPU. Google's build has no ready-made code for these cards, so the first time
  TensorFlow runs, the NVIDIA driver compiles it for the card. That can take several minutes, once; `qore-dlkit check` may pause
  there. It worked on the RTX PRO 2000 Blackwell we tested; full training was not tested, and some operations may not work yet.
- TensorFlow on GTX 900 cards runs on the processor only: these cards are older than anything Google's build supports, and
  `qore-dlkit check` says so. PyTorch uses the GPU on both.
- TensorFlow is built for CUDA 12 and PyTorch for CUDA 13. Both work from the same `python3`; using both on the GPU inside one running
  program is not tested.
- Ubuntu's own Python (services, `sudo`) prefers Ubuntu's version of a package that is installed twice, such as NumPy. To avoid that,
  use `/opt/qore/current/main/bin/python3`.
- The log is `/var/log/qore-dlkit.log`.

## Contributing

Bug reports and fixes are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), and [CHANGELOG.md](CHANGELOG.md) for what changed.
Security problems: please report them privately, as described in [SECURITY.md](SECURITY.md).

## Licences

This installer is free under the [MIT licence](LICENSE) and is provided as is, without any
warranty. It replaces your NVIDIA driver and Lambda Stack, so try it on a computer you can reinstall first.

The installer copies none of NVIDIA's, PyTorch's, Google's or Ubuntu's files: your computer downloads each part from its
maker (NVIDIA's apt repository, Ubuntu, PyPI and download.pytorch.org), and each part has its own licence. Python packages are
pinned to exact versions and checksums. The NVIDIA parts are not open source. By installing, you accept, as an adult and for
your organisation if you install for one:

- NVIDIA Driver License Agreement: https://www.nvidia.com/en-us/drivers/nvidia-license/
- CUDA Toolkit EULA: https://docs.nvidia.com/cuda/eula/index.html
- cuDNN: https://docs.nvidia.com/deeplearning/cudnn/latest/reference/eula.html
- NCCL: https://docs.nvidia.com/deeplearning/nccl/sla/index.html
- cuSPARSELt: https://docs.nvidia.com/cuda/cusparselt/license.html
- NVSHMEM: https://docs.nvidia.com/nvshmem/api/sla.html

`--yes` accepts these for you; use it only if you have read them. The install log records the date and how they were accepted.

- NVIDIA's driver licence says GeForce and Titan software is not licensed for data-centre use.
- NVIDIA's software is subject to US export laws; you are responsible for following them where you use it.

The full list is in [THIRD-PARTY.md](THIRD-PARTY.md).

## Trademarks

Qore Deep Learning Kit is an independent project. It is not affiliated with, endorsed by or sponsored by Lambda, Inc.,
NVIDIA Corporation, Canonical Ltd., Docker, Inc., Google LLC, the PyTorch Foundation, The Linux Foundation
or Project Jupyter. Their names are used here only to describe what this installer downloads, works with
or replaces.

Lambda and Lambda Stack are trademarks of Lambda, Inc. NVIDIA and CUDA are trademarks or registered
trademarks of NVIDIA Corporation in the U.S. and other countries. Ubuntu is a registered trademark of
Canonical Ltd. Docker is a trademark or registered trademark of Docker, Inc. in the United States and/or
other countries. PyTorch is a trademark of The Linux Foundation. TensorFlow and JAX are trademarks of
Google LLC. Other company and product names may be trademarks of the respective companies with which
they are associated.
