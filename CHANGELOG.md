# Changelog

## 2026.12 (pre-release)

First version.

- NVIDIA driver 620 or 580, chosen from the GPU, or your own choice with `--driver`.
- CUDA toolkit, PyTorch, TensorFlow, JAX and JupyterLab, pinned to exact versions and checksums.
- A screen to choose the parts, and `--skip`, `--docker`, `--all` and `--yes` for unattended installs.
- Optional Docker with GPU support.
- Replaces Lambda Stack, and puts apt back if the install stops early.
- `qore-dlkit check`, `rollback` and `uninstall`.
