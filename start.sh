#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
OPENCODE_WEB_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"
BUILD_DIR="$PROJECT_DIR/dist"
run() { /usr/bin/time -p "$@"; }

if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    run npm ci --no-audit --no-fund
  else
    run npm install --no-audit --no-fund
  fi
  if run node -e 'process.exit(require(process.argv[1]).scripts?.build ? 0 : 1)' "$PROJECT_DIR/package.json"; then
    run npm run build
  fi
  if [[ ! -f "$BUILD_DIR/index.html" ]]; then
    echo "Build did not produce $BUILD_DIR/index.html" >&2
    exit 1
  fi
elif [[ -f "$PROJECT_DIR/index.html" ]]; then
  run mkdir -p "$BUILD_DIR"
  run cp "$PROJECT_DIR/index.html" "$BUILD_DIR/index.html"
  for asset_dir in assets public; do
    if [[ -d "$PROJECT_DIR/$asset_dir" ]]; then
      run cp -a "$PROJECT_DIR/$asset_dir/." "$BUILD_DIR/"
    fi
  done
else
  # Keep startup diagnosable when a project has no application source yet.
  run mkdir -p "$BUILD_DIR"
  run node -e 'const fs=require("node:fs"); fs.writeFileSync(process.argv[1], "<!doctype html><html lang=\"en\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>Project source missing</title><body style=\"margin:0;min-height:100vh;display:grid;place-items:center;background:#10151d;color:#eaf1fa;font:16px system-ui\"><main style=\"max-width:600px;padding:32px\"><h1>Application source not found</h1><p>This project has no package.json or index.html to build. Add the application source, then restart the preview.</p></main></body></html>")' "$BUILD_DIR/index.html"
fi

run mkdir -p "$OPENCODE_WEB_DIR"
run node -e 'const fs=require("node:fs");const path=require("node:path");const project=path.resolve(process.argv[1]);const directory=path.resolve(process.argv[2]);if(!directory.startsWith(project+path.sep))throw Error("Built static directory must be inside PROJECT_DIR");fs.writeFileSync(process.argv[3],JSON.stringify({project,directory}))' "$PROJECT_DIR" "$BUILD_DIR" "$OPENCODE_WEB_DIR/deployment-output.json"
echo "Serving $BUILD_DIR on 0.0.0.0:$PORT"
run python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$BUILD_DIR"
