#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Makes the virtual environment of the Python service scenario (cover/pyapp.sh): work/pyapp/venv on Ubuntu's
# python3.12, with exact versions (those of work/py/venv, the functional suite's, without numpy, pytest and the rest
# the service does not use). Needs uv and network access. Usage: cover/srv/mkpyvenv.sh [--force]
set -euo pipefail
EV=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd); V=$EV/work/pyapp/venv
PINS=(fastapi==0.168.4 starlette==1.11.2 uvicorn==0.58.0 uvloop==0.24.0 httptools==0.9.0 websockets==17.4 orjson==3.13.0
      pydantic==2.14.4 pydantic-core==2.50.5 typing-inspection==0.4.5 annotated-types==0.8.0 annotated-doc==0.0.7
      typing-extensions==4.16.0 cryptography==51.0.1 cffi==2.1.1 pycparser==3.12 httpx==0.29.0 httpcore==1.0.9
      h11==0.16.0 anyio==4.16.0 idna==3.22 certifi==2026.11.20 click==8.5.1)
if [ -x "$V/bin/python" ] && [ "${1:-}" != --force ]; then echo "$V exists (--force to remake it)"; exit 0; fi
command -v uv > /dev/null || { echo "mkpyvenv: uv is not installed" >&2; exit 1; }
rm -rf "$V"; mkdir -p "$(dirname "$V")"
echo "[1/2] venv: $V (python3.12)"; uv venv -q --python /usr/bin/python3.12 "$V"
echo "[2/2] installing ${#PINS[@]} pinned packages"; uv pip install --python "$V/bin/python" "${PINS[@]}"
"$V/bin/python" -c 'import fastapi, uvicorn, uvloop, httptools, websockets, orjson, pydantic, cryptography, httpx; print("ok: fastapi", fastapi.__version__, "uvicorn", uvicorn.__version__)'
