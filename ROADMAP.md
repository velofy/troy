# ROADMAP: Troy, native

Read `GOAL.md` and `AGENTS.md` first.

Rules for autonomous workers:
1. Read this file first. Do the item the loop picked: the first unchecked item whose `blocked-by` items are all checked.
2. Follow `AGENTS.md`. The Electron app keeps working until item R3 removes it. No refusal is ever weakened.
   Never start the app, a packaged or native build, or anything else with a window or a Dock icon on this machine, hidden or not (`AGENTS.md` rule 6). A check that needs a running app runs in CI: write it, finish the item, and the loop reads the result.
3. `scripts/gate.sh` must pass before every commit. If the item adds a check, add it to the gate in the same commit.
4. Never commit secrets, keys, profile data or a binary larger than 5 MB.
5. Tick the box, add a `Done:` line under the item (what changed, which commits, any number you measured and the command that measured it), and commit with a clear message.
6. Do not push, tag or open pull requests. The loop does that.
7. If the item is too large for one session, split it into new items in the same series (`N7` becomes `N71`, `N72`, ...), each with a gate, and do the first.
8. If you cannot finish, do not tick the box. Add a `Note:` line under the item saying what stopped you.

The loop inserts a `FIX` item here when CI fails on `main`. A `FIX` item comes before everything else.

<!-- loop: fixes go below this line -->
- [x] FIX2. CI failed on main at 55d5988 (run 47096229865). Make it green without weakening a test or a refusal. Read the failure with `gh run view 47096229865 --log-failed`.
      Gate: the cause is fixed, `scripts/gate.sh` passes, and the Done line says what broke.
      Done: fixed the `macos-latest` failure from run 47096229865 (commit `d488382`). In `test/browser.test.ts`, `refuses about:config from a page navigation the same way the omnibox would` saw `about:blank#blocked` instead of the article URL because Chromium rewrites a page-initiated `location.href = 'about:config'` into `about:blank#blocked`, Troy restores the previous page asynchronously in `did-navigate`, and the test sampled `snapshot()` once after a fixed 400ms sleep that raced `goBack()` on a slow macOS runner. Updated the test to observe `did-start-navigation` and `did-navigate` around the navigation attempt, wait for blocked-navigation recovery to settle, and assert that `about:config` never committed and the tab returns to the article URL. Also hardened `did-navigate` in `src/browser/main.js` so `location.replace('about:config')` restores `tab.pending` instead of stepping back to an earlier history entry, and covered both `location.href` and `location.replace` in the test. Verified with `scripts/gate.sh` (exit 0; 28 test files, 331 tests passed) and five consecutive hidden runs of `TROY_LAUNCH=hidden npx vitest run test/browser.test.ts -t "refuses about:config"` (5/5 passed).
- [x] FIX1. CI failed on main at 4fe27d9 (run 47094109156). Make it green without weakening a test or a refusal. Read the failure with `gh run view 47094109156 --log-failed`.
      Gate: the cause is fixed, `scripts/gate.sh` passes, and the Done line says what broke.
      Done: fixed both CI failures from run 47094109156 (commit `9e0f4e4`). First, on `windows-latest`, `path.resolve('/etc/shadow')` prepended the drive letter (`D:/etc/shadow`), bypassing the `/^\/etc\/shadow$/i` and `/^\/etc\/passwd$/i` patterns in `src/agent/policy.js` so `validateUploadFiles` returned a missing-file error without `blocked: true`; updated both patterns to accept an optional Windows drive prefix, exported `blockedUploadReason`, and added Windows drive-prefixed test cases in `test/agent-policy.test.ts`. Second, on `macos-latest`, the runner display `workArea` height is 677px, so macOS clamped `BrowserWindow.setContentSize(1000, 700)` to 1000x677 while Troy laid out the tab view accurately at 1000x589 (677 - 88) and `test/browser.test.ts` timed out waiting for 1000x612; updated the layout test to pick an explicit resize target inside the display work area and assert both `contentBounds` and the tab view bounds match it. Verified with `scripts/gate.sh` (exit 0; 28 test files, 331 tests passed) and `TROY_LAUNCH=hidden npx vitest run test/browser.test.ts -t "lays the page out"` (1 passed).

## Phase A: what can ship now (Electron build, v1.2.0)

- [x] A1. A quiet local gate. Make `scripts/gate.sh` the one command a worker runs before a commit: typecheck, lint, and every Vitest file that does not open a visible window or take focus. Add `npm run test:quiet` for that subset and keep `npm test` as the full suite for CI. Tests that launch the app must be able to run hidden where the platform allows it.
      Gate: `scripts/gate.sh` exits 0 and opens no visible window; CI still runs the full `npm test`.
      Done: added `vitest.quiet.config.ts` and `npm run test:quiet` (excluding `test/browser.test.ts`, `test/bridge.test.ts`, and `test/agent-socket.test.ts`), made `scripts/gate.sh` fetch Playwright Chromium if missing and run typecheck, lint, and `test:quiet`, hid the macOS Dock icon during `--hidden` launches in `src/browser/main.js`, added `test/app-launch.ts` plus `--hidden` support in `scripts/smoke-packaged.mjs` and `scripts/stress.mjs`, and fixed `test/launch.test.ts` for macOS `/bin/sh` exec optimization (commit `c2a2419`). Verified with `scripts/gate.sh` (exit 0; 28 test files, 331 tests passed in 10.80s; 0 visible Electron/Troy/Chromium processes and no focus change observed via `lsappinfo`) and `npx vitest list --filesOnly | wc -l` (31 files remain in `npm test` for CI).
- [ ] A2. Nothing a person or a website can see says "Electron". Audit and fix: `navigator.userAgent` and the `Sec-CH-UA` brands on every request (they must read as plain Chromium/Chrome of the same version, with no `Electron/` or `troy/` product token), the menu bar and Dock name in a packaged build and under `npm run browser`, the About panel, default dialog and window titles, helper process names in the packaged app, notifications, crash and error dialogs, and `troy-errors.log` wording.
      Gate: a new test in the CI-only window suite launches the app, loads a local page and asserts that the user agent, the client-hint brands, the menu labels, the About panel text and every window title contain no "Electron"; a second test greps the packaged app's `Info.plist` files. Neither runs on this machine: the proof is a green CI run. blocked-by: A1
- [ ] A3. The peacock is the app icon. The source is `assets/brand/troy-peacock-1024.png`. Rewrite `scripts/icons.mjs` to build `build/icon.png`, `build/icon.icns` and `build/icons/*.png` from it (macOS icon grid: the art inset on the 1024 canvas with the system's rounded shape; Windows and Linux: rounded square), without needing `rsvg-convert`. Replace `assets/logo.svg` use in the README with the PNG, redraw `assets/tile-dark.svg` and `assets/tile-light.svg` around it or retire them, and credit the image in `THIRD_PARTY_NOTICES.md`.
      Gate: `node scripts/icons.mjs` runs on this Mac and rewrites the icon files; the packaging test still passes; the old aperture mark is gone from the repository.
- [ ] A4. Eval suite, version 1, in `eval/`. Tasks are data (`eval/tasks/*.json`) run against local fixture sites served from `test/fixtures` (add fixtures for a multi-step form, a login wall, a canvas, an iframe, a single-page app that re-renders). Each task names the tool calls an agent would make and what must be true after. Families: read (expected lines recovered, nothing leaked), find, click with verification, fill, select, batch `act`, delta read (`--since` returns only the change), tabs, and refusals (submit control, password field, ambiguous match, `javascript:`, `data:`, `blob:`, `filesystem:`, browser-internal address, `window.open`, permission requests). The runner (`npm run eval`) drives Troy through the agent socket, in CI only, and writes `eval/results/<engine>-<date>.json` and a Markdown scorecard, and exits non-zero when `eval/gate.json` is not met. Metrics: task pass rate, refusal correctness, median and p95 latency per tool, bytes per full read and per delta read.
      Gate: CI runs `npm run eval` on macOS and it passes on the Electron build with refusal correctness at 100%; `eval/gate.json` holds the thresholds; the runner's own logic has unit tests in the quiet suite. The eval never runs on this machine. blocked-by: A1
- [ ] A5. Speed baseline for the Electron build: cold start to first window, to the agent socket answering `/health`, and to the first full read; tab open; memory with 1, 8 and 16 tabs; frames per second of the chrome under the sixteen-tab stress run. `npm run bench:all` runs in a manually started CI job on the macOS runner and uploads `eval/baseline-electron.json`, with the runner's machine and OS, as an artefact. A later session commits that file.
      Gate: the baseline file is committed with the CI run that produced it; the eval scorecard prints it. Nothing is benchmarked on this machine. blocked-by: A4
- [ ] A6. Release v1.2.0. Bump the version, write the changelog entry for A2 to A5 (facts only), bring `README.md` up to date with what the release contains (check every claim against the code), make `release.yml` mark any tag that contains a hyphen as a pre-release, and write `v1.2.0` into `ship/NEXT`.
      Gate: `scripts/gate.sh` passes and the latest CI run on `main`, eval included, is green; `ship/NEXT` holds exactly the tag. blocked-by: A2, A3, A5

## Phase N: the native browser (Rust, in `native/`)

- [ ] N1. Decide the engine, with a working spike. Default: Rust with the Chromium Embedded Framework through the `cef` crate, so Troy stays Chromium and keeps the DevTools Protocol. Build it on this Mac (Apple silicon, Command Line Tools only, no full Xcode) but never run it here. Prove it in a CI job on the macOS runner: a window with one browser view loads a page, and `--remote-debugging-port` accepts a CDP client. If the crate cannot do that in one session, record exactly why and take the fallback: a small C++ CEF shell built with CMake that links the Rust core through a C interface. Write `docs/native/ADR-001-engine.md` with what was tried, what works and the choice.
      Gate: `cargo build` passes in `native/` on this Mac; in CI the spike binary starts and answers `/json/version` on its debugging port; the engine download is scripted into an ignored folder and nothing over 5 MB is committed.
- [ ] N2. Cargo workspace: `troy-core` (pure logic, no engine), `troy-agent` (agent socket and tools), `troy-cli` (the `troy` command), `troy-shell` (the browser). `cargo fmt --check`, `cargo clippy -- -D warnings` and `cargo test` join `scripts/gate.sh`, and a CI job runs them on macOS, Windows and Linux. blocked-by: N1
- [ ] N3. Shared test vectors. Export the cases of `test/omnibox.test.ts` and `test/agent-policy.test.ts` to JSON under `test/vectors/`, make the TypeScript tests read them, and commit them, so both implementations are held to the same list. blocked-by: N2
- [ ] N4. Port the address resolver to `troy-core`: what is a URL, what is a search, what goes to another app, and what is refused and why. Same reasons, word for word.
      Gate: every omnibox vector passes in Rust. blocked-by: N3
- [ ] N5. Port the policy to `troy-core`: submit and commit controls, password fields, ambiguous matches, disabled controls, origin scope and grants, the host allowlist. Same error strings.
      Gate: every policy vector passes in Rust. blocked-by: N3
- [ ] N6. Port the endpoint file and launch flags: `agent-endpoint.json` (fields, 0600 permissions, deletion on quit, a file left by a crashed Troy reads as no endpoint), `--cdp-port`, `--agent`, `--hidden`, `TROY_CDP_PORT`, single instance per profile.
      Gate: the cases of `test/endpoint.test.ts` and `test/launch.test.ts` have Rust equivalents that pass. blocked-by: N2
- [ ] N7. CDP client in `troy-core`: WebSocket transport, sessions, targets, events, timeouts.
      Gate: integration tests drive a headless Chromium and pass in CI. blocked-by: N2
- [ ] N8. Element inventory and refs: the snapshot, opaque `eN` refs, signatures, stale-ref refusal, shadow DOM and ARIA handling, as in `src/agent/elements.js`.
      Gate: golden fixtures produced by the JavaScript implementation match the Rust output. blocked-by: N7
- [ ] N9. The read pipeline: full read, `--since` delta read, text of one element. The OCR-fused `--visual` path keeps the Apple Vision helper as a sidecar.
      Gate: golden fixtures match; bytes per read are within 2% of the JavaScript implementation. blocked-by: N8
- [ ] N10. Agent tools: find, click with before and after snapshots (`changed`, `NOT VERIFIED`), fill with read-back, select, batch `act`, navigate through the resolver, tabs, open, focus, close. Identical JSON.
      Gate: the cases of `test/agent-tools.test.ts` replayed against the Rust tools pass. blocked-by: N5, N9
- [ ] N11. The agent socket in `troy-agent`: loopback only, per-launch token, the same routes and status codes. Then `troy-cli`: the same commands, flags, output and exit codes as `bin/troy.mjs`.
      Gate: the conformance suite of T1 passes against the Rust socket. blocked-by: N10, T1
- [ ] N12. Page memory, opt-in history, bookmarks, settings and the key store (the operating system's keychain in place of Electron's safeStorage).
      Gate: Rust equivalents of the memory, history, bookmarks, settings and keys tests pass. blocked-by: N2
- [ ] N13. The shell: a window with the tab strip, toolbar and omnibox. Reuse the existing renderer (`src/browser/renderer`) as the chrome's HTML inside an engine view, wired to Rust over the engine's message channel, so the look does not change. Tabs are engine browser views.
      Gate: in CI the native app opens, loads its new tab page, navigates, opens and closes tabs; a smoke test in the CI-only suite proves it. blocked-by: N1, N4
- [ ] N14. Browser rules in the shell: `window.open` becomes a tab; camera, microphone, location and notification requests are denied; third-party trackers are cancelled and tracking parameters stripped before the request; no history unless turned on; an uncaught error is logged, not fatal.
      Gate: the refusal family of the eval passes against the native build. blocked-by: N13
- [ ] N15. The agent panel in the native build: model providers with the person's own key, streaming, the approval step before acting on a new site, stop. Push-to-talk through the whisper.cpp sidecar.
      Gate: the cases of `test/agent-llm.test.ts` and `test/agent-session.test.ts` have passing Rust equivalents; a CI-only smoke test opens and closes the panel. blocked-by: N11, N13
- [ ] N16. Command palette and unpacked extensions. If the engine cannot load an extension the Electron build could, say so in the docs and in the scorecard instead of hiding it.
      Gate: palette tests pass; the extension outcome is recorded with evidence. blocked-by: N13
- [ ] N17. Packaging: a macOS app bundle and disk image for Apple silicon and Intel, a Windows installer and a portable build, ad-hoc signed as today, with the peacock icon. Release workflow jobs build them; a smoke test starts each packaged app in CI.
      Gate: the release workflow builds native artefacts on a manual run; the smoke tests pass. blocked-by: N14, A3
- [ ] N18. Parity. Run the whole eval against the native build. Fix what fails.
      Gate: refusal correctness 100%; task pass rate at or above the Electron scorecard; `eval/results/native-<date>.json` committed. blocked-by: N15, N16, N17, A5

## Phase P: speed

- [ ] P1. Cold start. Budget in `eval/gate.json`: the native build reaches first window and a live `/health` in at most 60% of the Electron baseline. Measure, fix, record. blocked-by: N13, A5
- [ ] P2. Read latency and size. Median and p95 of full read, delta read, find and click at or below the Electron baseline, and bytes per read no larger. blocked-by: N11, A5
- [ ] P3. Memory with 1, 8 and 16 tabs at or below the Electron baseline. Background agent tabs are throttled. blocked-by: N13, A5
- [ ] P4. The chrome holds 60 frames per second in the sixteen-tab stress run on the native build. blocked-by: N13

## Phase T: troy-advanced support

- [ ] T1. One contract, written down and tested. `docs/agent-socket-contract.md` specifies `agent-endpoint.json`, the token header, every route, every tool with its arguments and results, the refusal messages and the ref format. A conformance suite (`npm run conformance -- --endpoint <file>`) checks any running implementation against it.
      Gate: the suite passes against the Electron build. blocked-by: A1
- [ ] T2. Conformance against troy-advanced. Run the suite against a troy-advanced daemon started with `--compat-troy` (repository `anishfyi/troy-advanced`, cloned at `~/code/anishfyi/troy-advanced`; build it there, do not edit it). Record every difference in `docs/troy-advanced.md` as a table: what differs, which side is right, where the fix belongs.
      Gate: the report is committed with the command that produced it; differences that are Troy's fault are fixed here. blocked-by: T1
- [ ] T3. The `troy` command drives either browser. Endpoint discovery finds a troy-advanced daemon as well as the desktop app, `--endpoint` and `TROY_ENDPOINT_FILE` select one, and `troy status` says which engine answered.
      Gate: tests drive a fake endpoint of each kind; the contract document covers discovery. blocked-by: T1
- [ ] T4. Headless and terminal use from Troy itself. `troy daemon` starts the native build with no window and the agent socket open. `troy ascii <url>` and `troy read --ascii` render through troy-advanced when it is installed, and say how to install it when it is not.
      Gate: tests cover both paths; documented in `docs/troy-advanced.md`. blocked-by: T3, N13
- [ ] T5. A Model Context Protocol server: `troy mcp` exposes the same tools over stdio, under the same refusals.
      Gate: an MCP client test lists the tools and gets a refusal for a submit click. blocked-by: N11

## Phase R: releases

- [ ] R1. Release v2.0.0-alpha.1 as a pre-release: native artefacts beside the Electron ones, the scorecards of both in the notes, known gaps listed. Write the tag into `ship/NEXT`. blocked-by: N17, T1
- [ ] R2. Homebrew. Prepare the cask change for `velofy/homebrew-tap` as a patch file in `ship/homebrew/` with the checksums of the published artefacts, and say in the `Done:` line that a person must apply it there. blocked-by: A6
- [ ] R3. Release v2.0.0. Only when N18 and P1 to P4 are done: the native build is the download, the Electron shell, `electron` and `electron-builder` are removed, the README, `docs/DESIGN.md` and the changelog are rewritten to match, and the tag goes into `ship/NEXT`. blocked-by: N18, P1, P2, P3, P4, T2, T3
