#!/usr/bin/env bash
# cPanel Terminal / Git Version Control deployment helper for:
#   https://github.com/sipara27/Etutor-.git (branch: main)
#
# Usage:
#   ./deploy-cpanel.sh pull       # Pull latest main branch from GitHub
#   ./deploy-cpanel.sh backend    # Deploy mytutor-backend to BACKEND_ROOT
#   ./deploy-cpanel.sh frontend   # Build & deploy mytutor-frontend to FRONTEND_ROOT
#   ./deploy-cpanel.sh all        # Pull, deploy backend, build & deploy frontend
#
# Configure your cPanel paths once in ~/etutor-cpanel.conf:
#   BACKEND_ROOT="$HOME/api.yourdomain.com"
#   PYTHON_VENV="$HOME/virtualenv/api.yourdomain.com/3.9"
#   FRONTEND_ROOT="$HOME/yourdomain.com"
#   NODE_VENV="$HOME/nodevenv/yourdomain.com/20"

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GIT_URL="https://github.com/sipara27/Etutor-.git"
GIT_BRANCH="${GIT_BRANCH:-main}"
CONFIG_FILE="${CPANEL_CONF:-$HOME/etutor-cpanel.conf}"

if [ -f "$CONFIG_FILE" ]; then
  # shellcheck disable=SC1090
  source "$CONFIG_FILE"
fi

BACKEND_ROOT="${BACKEND_ROOT:-}"
PYTHON_VENV="${PYTHON_VENV:-}"
FRONTEND_ROOT="${FRONTEND_ROOT:-}"
NODE_VENV="${NODE_VENV:-}"
SKIP_FRONTEND_BUILD="${SKIP_FRONTEND_BUILD:-0}"

print_config_help() {
  cat << 'EOF'

Missing cPanel path configuration. Create ~/etutor-cpanel.conf once in cPanel Terminal:

  cat > ~/etutor-cpanel.conf << 'CONF'
  BACKEND_ROOT="$HOME/api.yourdomain.com"
  PYTHON_VENV="$HOME/virtualenv/api.yourdomain.com/3.9"
  FRONTEND_ROOT="$HOME/yourdomain.com"
  NODE_VENV="$HOME/nodevenv/yourdomain.com/20"
  CONF

Replace the paths above with your actual cPanel Python App & Node.js App paths.
EOF
}

pull_repo() {
  echo "==> Pulling $GIT_BRANCH from $GIT_URL ..."
  cd "$REPO_DIR"
  git remote set-url origin "$GIT_URL"
  git fetch origin "$GIT_BRANCH"
  git checkout "$GIT_BRANCH"
  git pull --ff-only origin "$GIT_BRANCH"
}

restart_passenger_app() {
  local interp="$1"
  local app_root="$2"
  touch "$app_root/tmp/restart.txt"
  if command -v cloudlinux-selector >/dev/null 2>&1; then
    local rel_root="${app_root#"$HOME"/}"
    cloudlinux-selector restart --json --interpreter "$interp" --app-root "$rel_root" >/dev/null 2>&1 || true
  fi
}

deploy_backend() {
  if [ -z "$BACKEND_ROOT" ] || [ -z "$PYTHON_VENV" ]; then
    echo "ERROR: BACKEND_ROOT and PYTHON_VENV must be set." >&2
    print_config_help >&2
    exit 1
  fi

  if [ ! -f "$PYTHON_VENV/bin/activate" ]; then
    echo "ERROR: Python virtualenv not found at $PYTHON_VENV/bin/activate" >&2
    exit 1
  fi

  mkdir -p "$BACKEND_ROOT"

  local src_backend_real dest_backend_real
  src_backend_real="$(cd "$REPO_DIR/mytutor-backend" && pwd -P)"
  dest_backend_real="$(cd "$BACKEND_ROOT" && pwd -P)"

  if [ "$src_backend_real" != "$dest_backend_real" ]; then
    echo "==> Syncing mytutor-backend -> $BACKEND_ROOT ..."
    (
      cd "$REPO_DIR/mytutor-backend"
      tar -cf - \
        --exclude='.git' \
        --exclude='.github' \
        --exclude='.submodule-git-backup' \
        --exclude='.venv' \
        --exclude='venv' \
        --exclude='node_modules' \
        --exclude='__pycache__' \
        --exclude='*.pyc' \
        --exclude='media' \
        --exclude='staticfiles' \
        --exclude='database_dumps/*.json' \
        --exclude='etutor_api/.env' \
        --exclude='.env' \
        --exclude='SECRET_KEY' \
        --exclude='tmp' \
        --exclude='.htaccess' \
        .
    ) | (
      cd "$BACKEND_ROOT"
      tar -xf -
    )
  else
    echo "==> BACKEND_ROOT matches repo directory; skipping file sync."
  fi

  mkdir -p "$BACKEND_ROOT/static" "$BACKEND_ROOT/media" "$BACKEND_ROOT/staticfiles" "$BACKEND_ROOT/tmp"

  echo "==> Activating Python virtualenv ($PYTHON_VENV) ..."
  set +u
  # shellcheck disable=SC1091
  source "$PYTHON_VENV/bin/activate"
  set -u
  cd "$BACKEND_ROOT"

  echo "==> Installing Python dependencies ..."
  pip install -r requirements.txt

  if [ ! -f "$BACKEND_ROOT/etutor_api/.env" ]; then
    echo "WARNING: $BACKEND_ROOT/etutor_api/.env does not exist yet!" >&2
    echo "Create it from $BACKEND_ROOT/etutor_api/.env.example before running migrations." >&2
    exit 1
  fi

  echo "==> Running Django checks, migrations, and collectstatic ..."
  python manage.py check
  python manage.py migrate --noinput
  python manage.py collectstatic --noinput

  echo "==> Restarting backend Passenger process ..."
  restart_passenger_app python "$BACKEND_ROOT"
  echo "Backend deployment complete!"
}

deploy_frontend() {
  if [ -z "$FRONTEND_ROOT" ] || [ -z "$NODE_VENV" ]; then
    echo "ERROR: FRONTEND_ROOT and NODE_VENV must be set." >&2
    print_config_help >&2
    exit 1
  fi

  if [ ! -f "$NODE_VENV/bin/activate" ]; then
    echo "ERROR: Node.js virtualenv not found at $NODE_VENV/bin/activate" >&2
    exit 1
  fi

  set +u
  # shellcheck disable=SC1091
  source "$NODE_VENV/bin/activate"
  set -u

  cd "$REPO_DIR/mytutor-frontend"

  if [ "$SKIP_FRONTEND_BUILD" != "1" ]; then
    echo "==> Installing frontend build dependencies & building Next.js ..."
    if [ -f package-lock.json ]; then
      npm ci --legacy-peer-deps || npm install --legacy-peer-deps
    else
      npm install --legacy-peer-deps
    fi
    NODE_OPTIONS="${NODE_OPTIONS:---max-old-space-size=4096}" npm run build
  fi

  if [ ! -f "$REPO_DIR/mytutor-frontend/.next/BUILD_ID" ]; then
    echo "ERROR: Missing .next/BUILD_ID in $REPO_DIR/mytutor-frontend." >&2
    echo "Run 'npm run build' in mytutor-frontend first or remove SKIP_FRONTEND_BUILD=1." >&2
    exit 1
  fi

  mkdir -p "$FRONTEND_ROOT" "$FRONTEND_ROOT/tmp"

  local src_frontend_real dest_frontend_real
  src_frontend_real="$(cd "$REPO_DIR/mytutor-frontend" && pwd -P)"
  dest_frontend_real="$(cd "$FRONTEND_ROOT" && pwd -P)"

  if [ "$src_frontend_real" != "$dest_frontend_real" ]; then
    echo "==> Syncing runtime frontend files -> $FRONTEND_ROOT ..."
    rm -rf "$FRONTEND_ROOT/.next"
    cp -f "$REPO_DIR/mytutor-frontend/app.js" "$FRONTEND_ROOT/app.js"
    cp -f "$REPO_DIR/mytutor-frontend/next.config.mjs" "$FRONTEND_ROOT/next.config.mjs"
    if [ -f "$REPO_DIR/mytutor-frontend/.env.production" ]; then
      cp -f "$REPO_DIR/mytutor-frontend/.env.production" "$FRONTEND_ROOT/.env.production"
    fi

    if [ -d "$REPO_DIR/mytutor-frontend/public" ]; then
      rm -rf "$FRONTEND_ROOT/public"
      cp -a "$REPO_DIR/mytutor-frontend/public" "$FRONTEND_ROOT/public"
    fi

    (
      cd "$REPO_DIR/mytutor-frontend"
      tar -cf - \
        --exclude='.next/cache' \
        --exclude='.next/types' \
        --exclude='.next/standalone' \
        .next
    ) | (
      cd "$FRONTEND_ROOT"
      tar -xf -
    )

    # Remove duplicate /(home)/page route entry if /page is also present in Next manifests
    node -e "const fs=require('fs'); for (const f of ['$FRONTEND_ROOT/.next/app-path-routes-manifest.json','$FRONTEND_ROOT/.next/server/app-paths-manifest.json']) { if (fs.existsSync(f)) { const j=JSON.parse(fs.readFileSync(f,'utf8')); if (j['/page'] && j['/(home)/page']) { delete j['/(home)/page']; fs.writeFileSync(f, JSON.stringify(j)); } } }"

    # Write slim runtime package.json so cPanel "Run NPM Install" only installs runtime deps
    cat > "$FRONTEND_ROOT/package.json" << 'PKG'
{
  "name": "etutor-web",
  "version": "0.1.0",
  "private": true,
  "scripts": {
    "start": "node app.js"
  },
  "dependencies": {
    "next": "14.2.35",
    "react": "18.3.1",
    "react-dom": "18.3.1",
    "sharp": "0.35.3"
  }
}
PKG

    if [ -L "$FRONTEND_ROOT/node_modules" ]; then
      echo "==> Updating slim runtime packages in Node.js virtual environment ..."
      (cd "$FRONTEND_ROOT" && npm install --omit=dev --no-audit --no-fund)
    else
      echo "NOTE: $FRONTEND_ROOT/node_modules symlink not found yet."
      echo "      In cPanel -> Setup Node.js App, click 'Run NPM Install' once, then 'Restart'."
    fi
  else
    echo "==> FRONTEND_ROOT matches repo directory; skipping runtime sync."
  fi

  echo "==> Restarting frontend Passenger process ..."
  restart_passenger_app nodejs "$FRONTEND_ROOT"
  echo "Frontend deployment complete!"
}

ACTION="${1:-all}"
case "$ACTION" in
  pull)
    pull_repo
    ;;
  backend)
    deploy_backend
    ;;
  frontend)
    deploy_frontend
    ;;
  all)
    pull_repo
    deploy_backend
    deploy_frontend
    ;;
  cpanel-hook)
    if [ ! -f "$CONFIG_FILE" ]; then
      echo "Skipping auto-deploy: $CONFIG_FILE not configured yet. Run ./deploy-cpanel.sh from cPanel Terminal."
      exit 0
    fi
    deploy_backend
    if [ -f "$REPO_DIR/mytutor-frontend/.next/BUILD_ID" ]; then
      SKIP_FRONTEND_BUILD=1 deploy_frontend
    else
      echo "Skipping frontend in cPanel UI hook (no prebuilt .next). Run './deploy-cpanel.sh frontend' in cPanel Terminal."
    fi
    ;;
  *)
    echo "Usage: $0 {pull|backend|frontend|all}" >&2
    exit 1
    ;;
esac
