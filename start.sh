#!/usr/bin/env bash
set -euo pipefail

timed() {
  /usr/bin/time -p "$@"
}

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

PORT="${PORT:-3000}"
DIST_DIR="$PROJECT_DIR/dist"
mkdir -p "$DIST_DIR"

# Build/static deploy: this project has no package build step.
# Refresh only the deployed web source inside the project.
timed rm -rf "$DIST_DIR"
timed mkdir -p "$DIST_DIR"
timed cp index.html game.js "$DIST_DIR/"

WEB_DIR="${OPENCODE_WEB_DIR:-${RUNNER_TEMP:-/home/runner/work/_temp}/omgithub-web}"
mkdir -p "$WEB_DIR"
printf '{"project":"%s","directory":"%s"}\n' "$PROJECT_DIR" "$DIST_DIR" > "$WEB_DIR/deployment-output.json"

# Serve the project-local build without detaching.
exec /usr/bin/time -p python3 -m http.server "$PORT" --directory "$DIST_DIR" --bind 127.0.0.1
