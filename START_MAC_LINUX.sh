#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r server/requirements.txt
if [ ! -f .env ]; then cp .env.example .env; fi
command -v ffmpeg >/dev/null || { echo 'Install FFmpeg with flite support first.'; exit 1; }
echo 'Open http://127.0.0.1:8000 after the server starts.'
python scripts/run_server.py
