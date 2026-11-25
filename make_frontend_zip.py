"""
Build a lightweight, cPanel-ready zip for the prebuilt Next.js frontend.

Why a slim runtime package.json?
Shared cPanel / CloudLinux servers kill `npm install` when installing all
1,192 dev + client-only packages. Because `.next/` is already prebuilt here,
the Node.js server (`app.js`) only needs `next`, `react`, `react-dom`, and
`sharp` (~24 Linux packages total) at runtime.
"""

import json
import os
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

BASE = Path(r"C:\Users\Beamlak Tamrat\Desktop\mytutor-platform\mytutor-platform")
FRONTEND_SRC = BASE / "mytutor-frontend"
FRONTEND_ZIP = BASE / "mytutor-frontend-deploy.zip"

RUNTIME_PKG = {
    "name": "etutor-web",
    "version": "0.1.0",
    "private": True,
    "scripts": {
        "start": "node app.js",
    },
    "dependencies": {
        "next": "14.2.35",
        "react": "18.3.1",
        "react-dom": "18.3.1",
        "sharp": "0.35.3",
    },
}

SKIP_NEXT_DIRS = {"cache", "types", "standalone"}


def build_runtime_lockfile(tmp_dir: Path) -> Path:
    pkg_path = tmp_dir / "package.json"
    pkg_path.write_text(json.dumps(RUNTIME_PKG, indent=2) + "\n", encoding="utf-8")
    npm_exe = "npm.cmd" if os.name == "nt" else "npm"
    subprocess.run(
        [npm_exe, "install", "--package-lock-only", "--ignore-scripts", "--no-audit", "--no-fund"],
        cwd=tmp_dir,
        check=True,
    )
    return tmp_dir / "package-lock.json"


def main() -> None:
    if not (FRONTEND_SRC / ".next" / "BUILD_ID").exists():
        raise FileNotFoundError("Missing .next/BUILD_ID. Run `npm run build` in mytutor-frontend first.")

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        lock_path = build_runtime_lockfile(tmp_dir)
        pkg_path = tmp_dir / "package.json"

        if FRONTEND_ZIP.exists():
            FRONTEND_ZIP.unlink()

        print(f"Building {FRONTEND_ZIP.name} ...")
        count = 0
        with zipfile.ZipFile(FRONTEND_ZIP, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
            # Top-level runtime config & startup file
            for fname in ("app.js", ".env.production", "next.config.mjs"):
                fpath = FRONTEND_SRC / fname
                zf.write(fpath, fname)
                count += 1

            # Slim runtime package.json & matching package-lock.json
            zf.write(pkg_path, "package.json")
            zf.write(lock_path, "package-lock.json")
            count += 2

            # public/ assets
            pub_dir = FRONTEND_SRC / "public"
            if pub_dir.exists():
                for path in sorted(pub_dir.rglob("*")):
                    if path.is_file():
                        zf.write(path, path.relative_to(FRONTEND_SRC))
                        count += 1

            # Prebuilt .next/ (skipping cache, types, standalone)
            next_dir = FRONTEND_SRC / ".next"
            for path in sorted(next_dir.rglob("*")):
                if path.is_dir():
                    continue
                rel = path.relative_to(FRONTEND_SRC)
                if any(part in SKIP_NEXT_DIRS for part in rel.parts):
                    continue
                zf.write(path, rel)
                count += 1

        size_mb = FRONTEND_ZIP.stat().st_size / (1024 * 1024)
        print(f"  -> {count} files ({size_mb:.1f} MB)")
        print(f"  -> {FRONTEND_ZIP}")


if __name__ == "__main__":
    main()
