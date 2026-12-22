# Changelog

## 2026.12.1 (pre-release, 22 December 2026)

`qore-dlkit check` now tests more, and the README explains more. The driver, CUDA and the Python packages are the same as
in 2026.12. To update, run the install command again: the Python packages are not downloaded again.

- `qore-dlkit check` shows each GPU's memory and PCIe link, and notes a card running on fewer lanes than it can use.
- With several GPUs, `check` also tests them together: copies between every pair, and an NCCL all-reduce. A hang is
  stopped after 3 minutes and reported, with a hint about the BIOS IOMMU and PCIe ACS settings. During an install this
  is a warning, repeated at the end, so a BIOS setting cannot block the install.
- Every GPU is tested, whatever `CUDA_VISIBLE_DEVICES` says.
- README: "Safe by design" (what the installer checks before it changes anything), "What's included", how updates
  work, and how to give one project its own PyTorch version.

The multi-GPU test has passed automated tests only; it has not run on a real multi-GPU computer yet. Reports are welcome.

## 2026.12 (pre-release)

First version.

- NVIDIA driver 620 or 580, chosen from the GPU, or your own choice with `--driver`.
- CUDA toolkit, PyTorch, TensorFlow, JAX and JupyterLab, pinned to exact versions and checksums.
- A screen to choose the parts, and `--skip`, `--docker`, `--all` and `--yes` for unattended installs.
- Optional Docker with GPU support.
- Replaces Lambda Stack, and puts apt back if the install stops early.
- `qore-dlkit check`, `rollback` and `uninstall`.
