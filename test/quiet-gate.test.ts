import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { describe, expect, it } from 'vitest'
import { canLaunchElectron, MAIN_ENTRY, troyLaunchConfig } from './app-launch.js'
import { WINDOW_TESTS } from '../vitest.quiet.config.js'

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..')

describe('quiet local gate configuration', () => {
  it('defines npm run test:quiet separately from full npm test', () => {
    const pkg = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8')) as {
      scripts: Record<string, string>
    }
    expect(pkg.scripts.test).toBe('vitest run')
    expect(pkg.scripts['test:quiet']).toBe('vitest run --config vitest.quiet.config.ts')
  })

  it('excludes only the window-opening Electron test files from the quiet suite', () => {
    expect(WINDOW_TESTS).toEqual([
      'test/browser.test.ts',
      'test/bridge.test.ts',
      'test/agent-socket.test.ts',
    ])
    for (const file of WINDOW_TESTS) {
      expect(fs.existsSync(path.join(root, file)), `${file} must exist`).toBe(true)
    }
  })

  it('keeps CI running the full npm test suite', () => {
    const ci = fs.readFileSync(path.join(root, '.github', 'workflows', 'ci.yml'), 'utf8')
    expect(ci).toContain('run: npm test')
    expect(ci).toContain('xvfb-run --auto-servernum npm test')
  })

  it('runs typecheck, lint, and test:quiet from scripts/gate.sh', () => {
    const gate = fs.readFileSync(path.join(root, 'scripts', 'gate.sh'), 'utf8')
    expect(gate).toContain('npm run --silent typecheck')
    expect(gate).toContain('npm run --silent lint')
    expect(gate).toContain('npm run --silent test:quiet')
  })
})

describe('hidden app launch helper', () => {
  it('launches Troy hidden by default with TROY_TEST=1', () => {
    const cfg = troyLaunchConfig({ userDataDir: '/tmp/troy-profile' }, {})
    expect(cfg.args).toEqual([MAIN_ENTRY, '--user-data-dir=/tmp/troy-profile', '--hidden'])
    expect(cfg.env.TROY_TEST).toBe('1')
  })

  it('does not add --hidden when an explicit launch mode flag is provided', () => {
    const cfg = troyLaunchConfig(
      { userDataDir: '/tmp/troy-profile', extraArgs: ['--foreground', '--cdp-port=9222'] },
      {},
    )
    expect(cfg.args).toEqual([
      MAIN_ENTRY,
      '--user-data-dir=/tmp/troy-profile',
      '--foreground',
      '--cdp-port=9222',
    ])
  })

  it('allows opting out of hidden mode and clearing inherited env vars', () => {
    const cfg = troyLaunchConfig(
      { userDataDir: '/tmp/troy-profile', hidden: false, env: { TROY_LAUNCH: undefined } },
      { TROY_LAUNCH: 'hidden', KEEP: 'yes' },
    )
    expect(cfg.args).toEqual([MAIN_ENTRY, '--user-data-dir=/tmp/troy-profile'])
    expect(cfg.env.TROY_LAUNCH).toBeUndefined()
    expect(cfg.env.KEEP).toBe('yes')
  })

  it('detects whether the platform can launch Electron', () => {
    expect(canLaunchElectron('darwin', {})).toBe(true)
    expect(canLaunchElectron('win32', {})).toBe(true)
    expect(canLaunchElectron('linux', {})).toBe(false)
    expect(canLaunchElectron('linux', { DISPLAY: ':99' })).toBe(true)
    expect(canLaunchElectron('linux', { WAYLAND_DISPLAY: 'wayland-0' })).toBe(true)
  })

  it('never launches where TROY_NO_APP=1, on any platform', () => {
    expect(canLaunchElectron('darwin', { TROY_NO_APP: '1' })).toBe(false)
    expect(canLaunchElectron('win32', { TROY_NO_APP: '1' })).toBe(false)
    expect(canLaunchElectron('linux', { TROY_NO_APP: '1', DISPLAY: ':99' })).toBe(false)
  })

  it('sets the no-app guard in the gate and in the loop', () => {
    const gate = fs.readFileSync(path.join(root, 'scripts', 'gate.sh'), 'utf8')
    const loop = fs.readFileSync(path.join(root, 'scripts', 'dexter-loop.sh'), 'utf8')
    for (const script of [gate, loop]) {
      expect(script).toContain('TROY_NO_APP=1')
      expect(script).toContain('ELECTRON_RUN_AS_NODE=1')
    }
    expect(loop).toContain('ELECTRON_OVERRIDE_DIST_PATH')
    expect(loop).toContain('watchdog')
  })
})
