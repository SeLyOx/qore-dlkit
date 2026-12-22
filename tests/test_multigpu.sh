#!/usr/bin/env bash
# The multi-GPU part of `qore-dlkit check`, run for real against a small fake PyTorch: healthy GPUs, one GPU, wrong data,
# a wrong sum and no NCCL. Needs only python3.   bash tests/test_multigpu.sh
# shellcheck disable=SC2034  # r is read inside the quoted conditions
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
W=$(mktemp -d /tmp/qmulti.XXXXXX); trap 'rm -rf "$W"' EXIT
pass=0 fail=0
sed -n '/^import sys, time, torch$/,/^PY$/p' "$here/install-qore-dlkit.sh" | sed '$d' > "$W/multi.py"
mkdir -p "$W/torch/cuda"
cat > "$W/torch/__init__.py" <<'PY'
# Tensors are descriptions, not data: ("arange", n) or ("full", value, n). Enough for the checks to do their real work.
import os
from . import cuda
float32 = "float32"
FAULT = os.environ.get("FAULT", "")
class T:
    def __init__(self, desc, dev): self.desc, self.dev = desc, dev
    def to(self, dev):
        d = self.desc
        if FAULT == "copy" and dev == "cuda:1" and self.dev == "cuda:0": d = ("arange", d[1] - 1)
        return T(d, dev)
    def cpu(self): return T(self.desc, "cpu")
    def __eq__(self, v): return T(("eq", self.desc[0] == "full" and self.desc[1] == v), self.dev)
    def all(self): return self.desc[1]
def arange(n, dtype=None, device=None): return T(("arange", n), device)
def full(shape, v, device=None): return T(("full", v, shape[0]), device)
def zeros(n, device=None): return T(("full", 0.0, n), device)
def equal(a, b): return a.desc == b.desc
PY
cat > "$W/torch/cuda/__init__.py" <<'PY'
import os
def device_count(): return int(os.environ.get("NGPU", "2"))
def synchronize(i=None): pass
def can_device_access_peer(i, j): return os.environ.get("P2P", "1") == "1"
PY
cat > "$W/torch/cuda/nccl.py" <<'PY'
import os
def is_available(ts): return os.environ.get("FAULT") != "nonccl"
def all_reduce(ts):
    s = sum(t.desc[1] for t in ts) + (1 if os.environ.get("FAULT") == "sum" else 0)
    for t in ts: t.desc = ("full", s, t.desc[2])
PY
run() { env "$@" PYTHONPATH="$W" python3 -s "$W/multi.py" > "$W/out" 2>&1; echo $?; }
t() { if eval "$2"; then pass=$((pass+1)); echo "ok   $1"; else fail=$((fail+1)); echo "FAIL $1"; sed 's/^/       | /' "$W/out"; fi; }
has() { grep -qF -- "$1" "$W/out"; }
r=$(run NGPU=4); t "4 healthy GPUs: both PASS" '(( r == 0 )) && has "PASS  GPU-to-GPU copies: all 12 pairs correct; direct (peer-to-peer) on 12 of 12" && has "PASS  NCCL all-reduce: correct across 4 GPUs"'
r=$(run NGPU=2 P2P=0); t "no peer-to-peer (GeForce): still PASS" '(( r == 0 )) && has "direct (peer-to-peer) on 0 of 2"'
r=$(run NGPU=1); t "one GPU visible: a NOTE, not a PASS or FAIL" '(( r == 0 )) && has "NOTE  GPUs together: not tested, PyTorch sees 1 GPU(s)" && ! has PASS'
r=$(run NGPU=0); t "no GPU visible: a NOTE, no crash" '(( r == 0 )) && has "sees 0 GPU(s)"'
r=$(run NGPU=2 FAULT=copy); t "a copy with wrong data: FAIL" '(( r == 1 )) && has "FAIL  GPU-to-GPU copies: RuntimeError: GPU 0 to GPU 1 gave wrong data"'
r=$(run NGPU=2 FAULT=sum); t "a wrong sum: FAIL" '(( r == 1 )) && has "FAIL  NCCL all-reduce: RuntimeError: GPU 0 has the wrong sum"'
r=$(run NGPU=2 FAULT=nonccl); t "no NCCL: FAIL, copies still PASS" '(( r == 1 )) && has "PASS  GPU-to-GPU copies" && has "PyTorch cannot use NCCL"'
echo "test_multigpu: pass=$pass fail=$fail"; (( fail == 0 ))
