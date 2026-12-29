#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
BUILD_DIR="$PROJECT_DIR/dist"
METADATA_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"

/usr/bin/time -p test -f "$PROJECT_DIR/public/index.html"
/usr/bin/time -p mkdir -p "$BUILD_DIR" "$METADATA_DIR"

# This is a dependency-free static game; Three.js is loaded from its pinned CDN URL.
if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    /usr/bin/time -p npm ci --no-audit --no-fund
  else
    /usr/bin/time -p npm install --no-audit --no-fund
  fi
fi

# Build the deployable static directory from the checked-in browser source.
/usr/bin/time -p cp -a "$PROJECT_DIR/public/." "$BUILD_DIR/"
/usr/bin/time -p node - "$PROJECT_DIR" "$BUILD_DIR" "$METADATA_DIR" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const [project, directory, metadata] = process.argv.slice(2).map(p => path.resolve(p));
fs.mkdirSync(metadata, { recursive: true });
fs.writeFileSync(path.join(metadata, 'deployment-output.json'), JSON.stringify({ project, directory }));
NODE

/usr/bin/time -p test -f "$BUILD_DIR/index.html"
echo "Serving $BUILD_DIR on 0.0.0.0:$PORT (foreground)."
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$BUILD_DIR"
