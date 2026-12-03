#!/usr/bin/env bash
# The check a worker runs before every commit. It must pass, and it must not open a visible window or take focus:
# a person is using this machine. The full suite (npm test) runs in CI on macOS, Windows and Linux after a push.
# Roadmap items add their own checks here as they land (the quiet test subset, cargo, the eval).
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d node_modules ]; then
  echo "gate: installing dependencies (npm ci)"
  npm ci --no-audit --no-fund
fi

if ! node -e "import('playwright').then(async ({ chromium }) => { const { existsSync } = await import('node:fs'); process.exit(existsSync(chromium.executablePath()) ? 0 : 1); })" 2>/dev/null; then
  echo "gate: fetching Playwright chromium for headless tests"
  npx playwright install chromium
fi

echo "gate: typecheck"
npm run --silent typecheck

echo "gate: lint"
npm run --silent lint

echo "gate: quiet tests"
npm run --silent test:quiet

if [ -f native/Cargo.toml ]; then
  echo "gate: cargo fmt, clippy, test"
  (cd native && cargo fmt --check && cargo clippy --all-targets -- -D warnings && cargo test --quiet)
fi

echo "gate: ok"
