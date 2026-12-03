import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { _electron as electron, type ElectronApplication } from 'playwright'

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..')
export const MAIN_ENTRY = path.join(root, 'src', 'browser', 'main.js')

const EXPLICIT_MODE_FLAGS = new Set([
  '--hidden',
  '--background',
  '-g',
  '--foreground',
  '--focus',
])

/**
 * Whether this host can launch Electron at all: macOS, Windows, or Linux with
 * an X11 or Wayland display (such as xvfb-run in CI).
 */
export function canLaunchElectron(
  platform: NodeJS.Platform = process.platform,
  env: NodeJS.ProcessEnv = process.env,
): boolean {
  // TROY_NO_APP=1 means a person is using this machine, so nothing with a window or a Dock icon may start.
  // scripts/gate.sh and scripts/dexter-loop.sh set it. Hidden is not enough: a hidden app can still reach the Dock.
  if (env.TROY_NO_APP === '1') return false
  if (platform !== 'linux') return true
  return Boolean(env.DISPLAY || env.WAYLAND_DISPLAY)
}

export interface LaunchTroyOptions {
  userDataDir: string
  extraArgs?: string[]
  env?: Record<string, string | undefined>
  /**
   * Launch hidden by default so tests do not open a visible window or take
   * focus unless they explicitly test foreground or visible window behaviour.
   */
  hidden?: boolean
}

export function troyLaunchConfig(
  options: LaunchTroyOptions,
  baseEnv: NodeJS.ProcessEnv = process.env,
): { args: string[]; env: Record<string, string> } {
  const hidden = options.hidden ?? true
  const extraArgs = options.extraArgs ?? []
  const hasExplicitMode = extraArgs.some((arg) => EXPLICIT_MODE_FLAGS.has(arg))
  const args = [
    MAIN_ENTRY,
    `--user-data-dir=${options.userDataDir}`,
    ...(hidden && !hasExplicitMode ? ['--hidden'] : []),
    ...extraArgs,
  ]

  const merged: Record<string, string | undefined> = {
    ...baseEnv,
    TROY_TEST: '1',
    ...options.env,
  }
  const env: Record<string, string> = {}
  for (const [key, value] of Object.entries(merged)) {
    if (value !== undefined) env[key] = value
  }
  return { args, env }
}

export function launchTroy(options: LaunchTroyOptions): Promise<ElectronApplication> {
  if (!canLaunchElectron()) {
    return Promise.reject(
      new Error('Troy is not started on this machine (TROY_NO_APP=1 or no display). Tests that need the app run in CI.'),
    )
  }
  return electron.launch(troyLaunchConfig(options))
}
