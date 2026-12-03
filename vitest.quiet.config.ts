import { configDefaults, defineConfig, mergeConfig } from 'vitest/config'
import baseConfig from './vitest.config.js'

// Test files that show a visible Electron window, trigger an OS notification,
// or take keyboard focus. They stay in the full `npm test` suite for CI and
// are excluded from `npm run test:quiet` and `scripts/gate.sh` so local runs
// never interrupt the person using this machine.
export const WINDOW_TESTS = [
  // Launches visible windows for --background/--foreground launch-mode tests,
  // needs a visible window for Chromium getUserMedia denial, and triggers an
  // OS notification in the safety-net tests.
  'test/browser.test.ts',
  // Spawns a second instance on the same profile, which triggers
  // second-instance and calls win.show() and win.focus().
  'test/bridge.test.ts',
  // Exercises page_handoff, which calls focusTab -> win.show() and win.focus().
  'test/agent-socket.test.ts',
]

export default mergeConfig(
  baseConfig,
  defineConfig({
    test: {
      exclude: [...configDefaults.exclude, ...WINDOW_TESTS],
    },
  }),
)
