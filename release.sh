#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
python3 Scripts/audit-public.py
bash test.sh
bash build.sh "${1:-universal}"
python3 Scripts/package-release.py
