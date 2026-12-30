#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${PORT:-3000}"
export PORT
cd "$PROJECT_DIR"

run_timed() { /usr/bin/time -p "$@"; }

# This is a dependency-free static game; only install when a package manifest exists.
if [[ -f package.json ]]; then
  if [[ -f package-lock.json ]]; then
    run_timed npm ci --no-audit --no-fund
  else
    run_timed npm install --no-audit --no-fund
  fi
fi

run_timed mkdir -p "$PROJECT_DIR/dist"
if [[ ! -f "$PROJECT_DIR/dist/index.html" || "$PROJECT_DIR/app/index.html" -nt "$PROJECT_DIR/dist/index.html" ]]; then
  run_timed cp "$PROJECT_DIR/app/index.html" "$PROJECT_DIR/dist/index.html"
fi

# Publish static deployment metadata for the worker and the runtime controller.
METADATA_DIR="${RUNNER_TEMP:-/home/runner/work/_temp}/omgithub-web"
run_timed mkdir -p "$METADATA_DIR"
run_timed node -e 'const fs=require("node:fs"); const path=require("node:path"); const project=path.resolve(process.argv[1]); const directory=path.join(project,"dist"); const data=JSON.stringify({project,directory}); for (const file of process.argv.slice(2).filter(Boolean)) { fs.mkdirSync(path.dirname(file),{recursive:true}); fs.writeFileSync(file,data); }' \
  "$PROJECT_DIR" "$METADATA_DIR/deployment-output.json" "${OPENCODE_WEB_DIR:-}/deployment-output.json"

# Run the runtime static server in the built directory; it serves in the foreground.
# Its default metadata is disabled because this build already published source and output paths.
cd "$PROJECT_DIR/dist"
run_timed env -u OPENCODE_WEB_DIR node "${RUNTIME_DIR:?}/scripts/default-start.mjs"
