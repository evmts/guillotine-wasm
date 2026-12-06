#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
python3 -Bu verify/prove.py | tee build/proofs.log
