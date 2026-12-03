# GOAL: Troy, native

**Status:** IN_PROGRESS

## Mission

Make Troy a native browser that is fast, measured, and free of Electron, without losing one refusal.

1. **No Electron, anywhere.** First, nothing a person or a website can see says "Electron": not the user agent, a menu, a dialog, a process name or the About panel. Then the shell itself is rewritten natively in Rust on Chromium, and the Electron app is removed once the native build passes the eval at parity.
2. **Measured.** An eval suite scores Troy on the jobs an agent does in it: read, find, click, fill, refuse. It reports pass rate, refusal correctness, latency and bytes per read. The eval gates every release.
3. **Fast.** The native build starts sooner, reads sooner and holds less memory than the Electron build it replaces. Budgets live in the eval gate and are checked, not claimed.
4. **One contract, two browsers.** Troy and troy-advanced speak the same agent socket contract. A conformance suite proves it against both, and the `troy` command drives either.
5. **A mark worth looking at.** The app icon is the peacock in `assets/brand/troy-peacock-1024.png`.

## Verification gate

Every commit passes `scripts/gate.sh` locally. Every push passes CI on macOS, Windows and Linux. Every release passes the eval gate in `eval/gate.json`.

## What ships, and when

- **v1.2.0** (still Electron): the name fix, the peacock icon, the eval suite, the baseline numbers.
- **v2.0.0-alpha.N** (pre-release): the native build, offered beside the Electron build.
- **v2.0.0**: the native build is the download. Only when it meets or beats the Electron baseline on every gate in `eval/gate.json`, with refusal correctness at 100%.

Releases are cut by the loop, never by a worker: a worker writes the tag into `ship/NEXT`; the loop tags it when CI is green on that commit.
