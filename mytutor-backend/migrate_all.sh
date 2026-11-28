#!/usr/bin/env bash
set -euo pipefail

# Optional: pass virtualenv path as first argument or export PYTHON_VENV
PYTHON_VENV="${1:-${PYTHON_VENV:-}}"
if [ -n "$PYTHON_VENV" ] && [ -f "$PYTHON_VENV/bin/activate" ]; then
  set +u
  # shellcheck disable=SC1091
  source "$PYTHON_VENV/bin/activate"
  set -u
fi

python manage.py migrate --noinput
