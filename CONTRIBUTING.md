# Contributing

## Reporting a problem

Open an issue with your Ubuntu version, your GPU, and the log at `/var/log/qore-dlkit.log`. Read the log first and remove
anything you do not want to share.

## Changing the installer

`install-qore-dlkit.sh` is one Bash file, and it runs as root on other people's computers. Keep changes small and add a test to
`tests/test_flow.sh` for each one.

| Check | What it covers | Time |
|---|---|---|
| `shellcheck -S warning install-qore-dlkit.sh tests/*.sh tools/*.sh` | Bash mistakes | seconds |
| `bash tests/test_flow.sh` | The whole flow with fake system commands. Changes nothing on your computer | 3 minutes |
| `bash tests/sim_pin.sh 24.04` | The `--driver=keep` rule against NVIDIA's live repository | 1 minute |
| `bash tests/sim_apt.sh` | The driver step against the live repositories. Downloads 400 MB, installs nothing | 8 minutes |

The first two run on every push.

## Making a release

1. Change the versions in `tools/update-locks.sh`, and the release name and drivers in `install-qore-dlkit.sh`.
2. Run `bash tools/update-locks.sh`. It needs [uv](https://docs.astral.sh/uv/).
3. Run all four checks.
4. Install on real computers, and make sure `qore-dlkit check` passes on each.
5. Update `CHANGELOG.md`, and the badges and version table in `README.md`, then tag the release.
