#!/usr/bin/env bash
# The Control Center opens on a real (virtual) display and keeps running; unit tests pass.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -m unittest -v tests/test_control_center.py
rm -f "${XDG_RUNTIME_DIR:-/tmp}/zeroai-control-center.pid"
set +e
ZEROAI_CC_SAMPLE=1 timeout 6 python3 control-center/zeroai-control-center.py 2> /tmp/cc-err.log
code=$?
set -e
if [ "$code" != 124 ]; then
  cat /tmp/cc-err.log >&2
  echo "FAIL: the Control Center exited (code $code) instead of staying open" >&2
  exit 1
fi
if grep -q Traceback /tmp/cc-err.log; then cat /tmp/cc-err.log >&2; echo "FAIL: Python error while running" >&2; exit 1; fi
echo "PASS: Control Center starts and stays open"
