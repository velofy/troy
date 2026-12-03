#!/usr/bin/env bash
# Hands ROADMAP.md to Dexter, one item per session, and ships what passes.
#
# Each turn of the loop:
#   1. stops if ~/.dexter/agent/PAUSE exists, if the session budget is spent, or if the tree is dirty
#   2. if CI is red on main, puts a FIX item at the top of the roadmap
#   3. picks the first unchecked roadmap item whose blocked-by items are done
#   4. runs one headless Dexter session on it (the worker commits; it never pushes)
#   5. runs scripts/gate.sh, scans what would be pushed for secrets and large files, then pushes to main
#   6. waits for CI on that commit
#   7. if ship/NEXT names a tag and CI is green, tags it; the release workflow builds and publishes
#
# Guards, all overridable from the environment:
#   TROY_LOOP_MODEL            google/gemini-4-neon   the model every session runs on
#   TROY_LOOP_THINKING         high
#   TROY_LOOP_PER_HOUR         3      sessions in any hour
#   TROY_LOOP_MAX_SESSIONS     40     sessions per start of this script; start it again to grant more
#   TROY_LOOP_SESSION_MINUTES  50     a session is stopped after this long
#
#   scripts/dexter-loop.sh            run until the roadmap is done or a guard stops it
#   scripts/dexter-loop.sh --once     one item
#   scripts/dexter-loop.sh --dry-run  print the item and the prompt, start nothing
#
# To pause from anywhere:  touch ~/.dexter/agent/PAUSE     To resume: remove it and start the script again.
# State and logs: .dexter-loop/ (ignored by Git).
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
MODEL="${TROY_LOOP_MODEL:-google/gemini-4-neon}"
THINKING="${TROY_LOOP_THINKING:-high}"
PER_HOUR="${TROY_LOOP_PER_HOUR:-3}"
MAX_SESSIONS="${TROY_LOOP_MAX_SESSIONS:-40}"
SESSION_MINUTES="${TROY_LOOP_SESSION_MINUTES:-50}"
STATE="$ROOT/.dexter-loop"
PAUSE="$HOME/.dexter/agent/PAUSE"
ONCE=0
DRY=0
for arg in "$@"; do
  case "$arg" in
    --once) ONCE=1 ;;
    --dry-run) DRY=1 ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done
mkdir -p "$STATE"
touch "$STATE/sessions.tsv"

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$STATE/loop.log"; }
stop() { log "STOP: $*"; printf '%s\n' "$*" > "$STATE/STOPPED"; exit "${2:-1}"; }

# The first unchecked item whose blocked-by items are all ticked, with its indented lines. Prints "<id>\t<text>".
next_item() {
  python3 - "$ROOT/ROADMAP.md" <<'PY'
import re, sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
item = re.compile(r"^\s*- \[( |x|X)\] (.*)$")
items = []
for i, line in enumerate(lines):
    m = item.match(line)
    if not m:
        continue
    body = [m.group(2).strip()]
    j = i + 1
    while j < len(lines) and lines[j].startswith(" ") and not item.match(lines[j]) and lines[j].strip():
        body.append(lines[j].strip()); j += 1
    first = body[0]
    mid = re.match(r"^([A-Za-z]+\d+)\.", first)
    text = " ".join(body)
    dep = re.search(r"blocked-by:\s*([A-Za-z0-9 ,]+)", text)
    deps = [t for t in re.split(r"[,\s]+", dep.group(1)) if re.match(r"^[A-Za-z]+\d+$", t)] if dep else []
    items.append(dict(id=mid.group(1) if mid else "", text=text, checked=m.group(1).lower() == "x", deps=deps, hard=bool(re.search(r"\bBLOCKED\b", text))))
done = {it["id"] for it in items if it["checked"] and it["id"]}
for it in items:
    if it["checked"] or it["hard"]:
        continue
    if all(d in done for d in it["deps"]):
        print(f'{it["id"]}\t{it["text"]}')
        break
PY
}

item_is_ticked() {  # $1 = id
  grep -Eq "^[[:space:]]*- \[[xX]\] $1\." "$ROOT/ROADMAP.md"
}

sessions_last_hour() {
  local now cutoff
  now=$(date +%s); cutoff=$((now - 3600))
  awk -v c="$cutoff" '$1 >= c' "$STATE/sessions.tsv" | wc -l | tr -d ' '
}

# CI state for a commit on main: prints "<status> <conclusion> <run id>" for the ci workflow, or nothing.
ci_state() {
  gh run list --workflow ci.yml --branch main --commit "$1" --limit 1 --json status,conclusion,databaseId \
    --jq '.[0] | select(. != null) | "\(.status) \(.conclusion) \(.databaseId)"' 2>/dev/null
}

wait_ci() {  # $1 = sha. Returns 0 green, 1 red, 2 unknown after 60 minutes.
  local i state
  for i in $(seq 1 120); do
    state="$(ci_state "$1")"
    case "$state" in
      "completed success "*) return 0 ;;
      "completed "*) return 1 ;;
    esac
    sleep 30
  done
  return 2
}

insert_fix() {  # $1 = sha, $2 = run id
  python3 - "$ROOT/ROADMAP.md" "$1" "$2" <<'PY'
import re, sys
path, sha, run = sys.argv[1:4]
text = open(path, encoding="utf-8").read()
if re.search(r"^\s*- \[ \] FIX\d+\.", text, re.M):
    sys.exit(0)  # one open fix at a time
n = 1 + max([int(x) for x in re.findall(r"- \[[ xX]\] FIX(\d+)\.", text)] or [0])
marker = "<!-- loop: fixes go below this line -->"
entry = (f"{marker}\n- [ ] FIX{n}. CI failed on main at {sha[:7]} (run {run}). Make it green without weakening a test or a refusal. "
         f"Read the failure with `gh run view {run} --log-failed`.\n"
         f"      Gate: the cause is fixed, `scripts/gate.sh` passes, and the Done line says what broke.")
if marker not in text:
    sys.exit("roadmap has no fix marker")
open(path, "w", encoding="utf-8").write(text.replace(marker, entry, 1))
PY
}

# Refuse to push a secret or a large file. Looks only at what main does not have yet.
scan_outgoing() {
  local bad=0 f size
  if git diff origin/main..HEAD | grep -E '^\+' | grep -Eq 'AIza[0-9A-Za-z_-]{30,}|sk-[A-Za-z0-9_-]{24,}|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|xox[baprs]-[A-Za-z0-9-]{20,}'; then
    log "scan: something that looks like a secret is in the outgoing commits"; bad=1
  fi
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    size=$(wc -c < "$f" | tr -d ' ')
    if [ "$size" -gt 5242880 ]; then log "scan: $f is $size bytes (limit 5 MB)"; bad=1; fi
  done < <(git diff --name-only --diff-filter=AM origin/main..HEAD)
  return $bad
}

build_prompt() {  # $1 = item text, $2 = heal note or empty
  cat <<EOF
You are the dexter keepalive worker. Work in the current repository.

Execute exactly ONE item from ROADMAP.md. The loop picked:
  $1
EOF
  if [ -n "$2" ]; then
    cat <<EOF

Recovery: the previous attempt at this item did not finish.
  $2
  Inspect git status, git log and the failure, find the cause, repair it, and complete the item.
EOF
  fi
  cat <<'EOF'

Rules:
1. Read ROADMAP.md, AGENTS.md and GOAL.md first.
2. Follow the 'Rules for autonomous workers' in ROADMAP.md: scripts/gate.sh passes before every commit,
   never commit secrets, tick the checkbox, add the Done line, small clear commits.
3. Do NOT push, tag or open pull requests. The loop does that after you finish.
4. If you find uncommitted changes you did not make, stop immediately without changing anything.
5. If the item is blocked or cannot be finished this session, stop and say why. Do not tick the box.
EOF
}

run_session() {  # $1 = prompt, $2 = log file. Returns the session's exit code, or 124 on timeout.
  local pid waited=0 limit=$((SESSION_MINUTES * 60))
  dexter -p --model "$MODEL" --thinking "$THINKING" "$1" < /dev/null > "$2" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep 10; waited=$((waited + 10))
    if [ "$waited" -ge "$limit" ]; then
      log "session passed $SESSION_MINUTES minutes; stopping it"
      pkill -TERM -P "$pid" 2>/dev/null; kill -TERM "$pid" 2>/dev/null; sleep 5; kill -KILL "$pid" 2>/dev/null
      return 124
    fi
  done
  wait "$pid"
}

ship_if_asked() {  # after CI is green on HEAD
  local tag
  [ -f ship/NEXT ] || return 0
  tag="$(head -1 ship/NEXT | tr -d ' \r\n')"
  if ! printf '%s' "$tag" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+(-[a-z]+\.[0-9]+)?$'; then
    log "ship/NEXT does not hold a valid tag: '$tag'"; return 0
  fi
  if git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null 2>&1; then
    log "tag $tag is already published"
  else
    log "shipping $tag: tagging $(git rev-parse --short HEAD)"
    git tag -a "$tag" -m "Troy $tag" && git push -q origin "$tag" || { log "could not push tag $tag"; return 0; }
  fi
  git rm -q ship/NEXT
  printf -- '- %s  %s  %s\n' "$tag" "$(git rev-parse --short HEAD)" "$(date '+%Y-%m-%d')" >> ship/SHIPPED.md
  git add ship/SHIPPED.md && git commit -q -m "Shipped $tag" -m "The loop tagged $tag after CI passed. The release workflow builds and publishes it." && git push -q origin main
}

[ -d node_modules ] || { log "installing dependencies"; npm ci --no-audit --no-fund >> "$STATE/loop.log" 2>&1 || stop "npm ci failed"; }
rm -f "$STATE/STOPPED"
ran=0
last_item=""
fails=0
heal=""
log "loop start: model $MODEL, thinking $THINKING, at most $PER_HOUR sessions an hour and $MAX_SESSIONS in this run"

while :; do
  [ -f "$PAUSE" ] && stop "PAUSE file present ($PAUSE)" 0
  [ "$ran" -ge "$MAX_SESSIONS" ] && stop "session budget spent ($MAX_SESSIONS). Start the script again to grant more." 0
  if [ "$(sessions_last_hour)" -ge "$PER_HOUR" ]; then sleep 300; continue; fi
  if [ -n "$(git status --porcelain)" ]; then stop "the working tree is not clean; a person needs to look"; fi
  [ "$(git branch --show-current)" = "main" ] || stop "not on main"
  git fetch -q origin && git merge -q --ff-only origin/main 2>/dev/null || stop "main has diverged from origin/main"

  head_sha="$(git rev-parse HEAD)"
  state="$(ci_state "$head_sha")"
  case "$state" in
    "completed success "*) ship_if_asked ;;
    "completed "*)
      run_id="${state##* }"
      insert_fix "$head_sha" "$run_id"
      if [ -n "$(git status --porcelain ROADMAP.md)" ]; then
        git add ROADMAP.md && git commit -q -m "Roadmap: CI is red at ${head_sha:0:7}" -m "The loop added a FIX item for run $run_id." && git push -q origin main
        log "CI is red at ${head_sha:0:7}; added a FIX item"
      fi ;;
  esac

  picked="$(next_item)"
  [ -n "$picked" ] || stop "no actionable roadmap item is left" 0
  id="${picked%%$'\t'*}"
  text="${picked#*$'\t'}"
  if [ "$id" != "$last_item" ]; then fails=0; heal=""; last_item="$id"; fi
  prompt="$(build_prompt "$text" "$heal")"
  if [ "$DRY" -eq 1 ]; then printf 'next item: %s\n\n%s\n' "$id" "$prompt"; exit 0; fi

  ran=$((ran + 1))
  n="$(printf '%04d' "$(($(wc -l < "$STATE/sessions.tsv") + 1))")"
  log "session $n: $id on $MODEL"
  printf '%s\t%s\t%s\n' "$(date +%s)" "$n" "$id" >> "$STATE/sessions.tsv"
  run_session "$prompt" "$STATE/session-$n.log"
  code=$?

  problem=""
  if [ -n "$(git status --porcelain)" ]; then
    git stash push -q -u -m "dexter-loop: left uncommitted by session $n ($id)"
    problem="the session left uncommitted changes; they are in git stash (see git stash list)"
  elif [ "$code" -ne 0 ]; then
    problem="the session exited with code $code (see .dexter-loop/session-$n.log)"
  elif ! item_is_ticked "$id"; then
    problem="the session finished without ticking $id"
  elif ! scripts/gate.sh > "$STATE/gate-$n.log" 2>&1; then
    problem="scripts/gate.sh fails after the session; the end of its output: $(tail -5 "$STATE/gate-$n.log" | tr '\n' ' ' | cut -c1-400)"
  fi

  if [ -n "$problem" ]; then
    fails=$((fails + 1))
    log "session $n did not land: $problem"
    [ "$fails" -ge 2 ] && stop "two attempts at $id did not land. Last problem: $problem"
    heal="$problem"
    [ "$ONCE" -eq 1 ] && exit 1
    continue
  fi
  fails=0; heal=""

  if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
    git fetch -q origin
    if ! git merge-base --is-ancestor origin/main HEAD; then
      log "main moved on the remote during the session; rebasing onto it"
      git rebase -q origin/main || { git rebase --abort 2>/dev/null; stop "could not rebase the session's commits onto origin/main"; }
      scripts/gate.sh > "$STATE/gate-$n-rebased.log" 2>&1 || stop "scripts/gate.sh fails after rebasing onto origin/main"
    fi
    scan_outgoing || stop "the outgoing commits did not pass the secret and size scan; nothing was pushed"
    git push -q origin main || stop "push to main failed"
    pushed="$(git rev-parse HEAD)"
    log "pushed $id at ${pushed:0:7}; waiting for CI"
    wait_ci "$pushed"; ci=$?
    case "$ci" in
      0) log "CI is green at ${pushed:0:7}"; ship_if_asked ;;
      1) log "CI is red at ${pushed:0:7}; the next turn adds a FIX item" ;;
      *) log "CI did not finish in 60 minutes at ${pushed:0:7}" ;;
    esac
  else
    log "session $n ticked $id without a new commit"
  fi
  [ "$ONCE" -eq 1 ] && exit 0
  sleep 20
done
