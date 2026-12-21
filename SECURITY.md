# Security

The installer runs as root and replaces the NVIDIA driver, so security problems matter here.

## Reporting a problem

Please report it privately: open the **Security** tab of this repository and choose **Report a vulnerability**. Do not open
a public issue for it. Say what you found, how to repeat it, and which release you used (`qore-dlkit --help` shows it).

You will get an answer within a few days. A fix is published as a new release, and the report is credited unless you ask
otherwise.

## What the installer trusts

- NVIDIA's CUDA apt repository, checked with NVIDIA's signing key, whose download is checked against a fixed checksum.
- Ubuntu's own archive.
- PyPI and download.pytorch.org: every Python package is pinned to an exact version and checksum in `locks/`.

Nothing is sent anywhere: the installer has no telemetry.
