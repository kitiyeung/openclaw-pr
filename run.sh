#!/bin/bash
# usage: run.sh <label> <openclaw.mjs>   (fresh state for each config shape, stub memory plugin)
set -u
label=$1; cli=$2
run() { # name, plugins-json, plugin-location(load|workspace|none)
  local d; d=$(mktemp -d); mkdir -p "$d/state" "$d/ws-main" "$d/ws-reader"
  local plug=""
  case $3 in
    load|nokind) plug="$d/basic-memory" ;;
    workspace) plug="$d/ws-main/.openclaw/extensions/basic-memory" ;;
  esac
  if [ -n "$plug" ]; then
    mkdir -p "$plug"
    echo '{"id":"basic-memory","kind":"memory","configSchema":{"type":"object"}}' >"$plug/openclaw.plugin.json"
    echo 'module.exports = { id: "basic-memory", kind: "memory", register() {} };' >"$plug/index.js"
    chmod -R go-w "$d"
  fi
  if [ "$3" = nokind ]; then
    echo '{"id":"basic-memory","configSchema":{"type":"object"}}' >"$plug/openclaw.plugin.json"
    echo 'module.exports = { id: "basic-memory", register() {} };' >"$plug/index.js"
  fi
  local plugins=$2
  [[ "$3" = load || "$3" = nokind ]] && plugins=$(jq -c --arg p "$plug" '.load={paths:[$p]}' <<<"$2")
  jq -n --argjson p "$plugins" --arg m "$d/ws-main" --arg r "$d/ws-reader" \
    '{agents:{ownership:"explicit",entries:{main:{workspace:$m},reader:{workspace:$r}}},plugins:$p}' >"$d/state/openclaw.json"
  local out
  out=$(cd "$d" && env -u CLAUDECODE HOME="$d" OPENCLAW_STATE_DIR="$d/state" OPENCLAW_CONFIG_PATH="$d/state/openclaw.json" \
    node "$cli" doctor --lint --only core/doctor/workspace-suggestions --severity-min info --json 2>"$d/err")
  echo "== $label / $1: agents told to set up memory: $(jq -r '[.findings[]?|select(.message|test("Memory system not found|Optional workspace MEMORY.md"))|.message|capture("Agent \"(?<a>[^\"]+)\"").a]|join(", ")|if .=="" then "none" else . end' <<<"$out" 2>/dev/null || { echo ERROR; head -c 600 <<<"$out"; head -5 "$d/err"; })"
  rm -rf "$d"
}
run slot-only '{"slots":{"memory":"basic-memory"}}' load
run entry-enabled '{"slots":{"memory":"basic-memory"},"entries":{"basic-memory":{"enabled":true}}}' load
run entry-disabled '{"slots":{"memory":"basic-memory"},"entries":{"basic-memory":{"enabled":false}}}' load
run denied '{"slots":{"memory":"basic-memory"},"deny":["basic-memory"]}' load
run no-kind '{"slots":{"memory":"basic-memory"}}' nokind
run slot-none '{"slots":{"memory":"none"}}' none
run workspace-slot-only '{"slots":{"memory":"basic-memory"}}' workspace
run workspace-enabled '{"slots":{"memory":"basic-memory"},"entries":{"basic-memory":{"enabled":true}}}' workspace
# plain doctor, slot only
d=$(mktemp -d); mkdir -p "$d/state" "$d/ws-main" "$d/ws-reader" "$d/basic-memory"
echo '{"id":"basic-memory","kind":"memory","configSchema":{"type":"object"}}' >"$d/basic-memory/openclaw.plugin.json"
echo 'module.exports = { id: "basic-memory", kind: "memory", register() {} };' >"$d/basic-memory/index.js"
chmod -R go-w "$d"
jq -n --arg d "$d" '{agents:{ownership:"explicit",entries:{main:{workspace:($d+"/ws-main")},reader:{workspace:($d+"/ws-reader")}}},plugins:{slots:{memory:"basic-memory"},load:{paths:[$d+"/basic-memory"]}}}' >"$d/state/openclaw.json"
out=$(cd "$d" && env -u CLAUDECODE HOME="$d" OPENCLAW_STATE_DIR="$d/state" OPENCLAW_CONFIG_PATH="$d/state/openclaw.json" node "$cli" doctor --non-interactive 2>&1)
echo "== $label / slot-only, plain doctor: 'Memory system not found' lines: $(grep -cE "Memory system not found|Optional workspace MEMORY.md" <<<"$out"); 'Workspace' box: $(grep -c 'Workspace' <<<"$out")"
rm -rf "$d"
# memory search turned off: for every agent, and for one of two
for shape in all-off reader-off; do
  d=$(mktemp -d); mkdir -p "$d/state" "$d/ws-main" "$d/ws-reader"
  jq -n --arg m "$d/ws-main" --arg r "$d/ws-reader" --arg s "$shape" '{agents:{ownership:"explicit",entries:{main:{workspace:$m},reader:{workspace:$r}}}} | if $s=="all-off" then .memory.search.enabled=false else .agents.entries.reader.memory.search.enabled=false end' >"$d/state/openclaw.json"
  out=$(cd "$d" && env -u CLAUDECODE HOME="$d" OPENCLAW_STATE_DIR="$d/state" OPENCLAW_CONFIG_PATH="$d/state/openclaw.json" node "$cli" doctor --lint --only core/doctor/workspace-suggestions --severity-min info --json 2>/dev/null)
  echo "== $label / memory search $shape: agents told to set up memory: $(jq -r '[.findings[]?|select(.message|test("Memory system not found|Optional workspace MEMORY.md"))|.message|capture("Agent \"(?<a>[^\"]+)\"").a]|join(", ")|if .=="" then "none" else . end' <<<"$out")"
  rm -rf "$d"
done
# the text the user reads
d=$(mktemp -d); mkdir -p "$d/state" "$d/ws"
echo "{\"agents\":{\"entries\":{\"main\":{\"workspace\":\"$d/ws\"}}}}" >"$d/state/openclaw.json"
echo "== $label / plain doctor, default config, empty workspace, the note:"
(cd "$d" && env -u CLAUDECODE HOME="$d" OPENCLAW_STATE_DIR="$d/state" OPENCLAW_CONFIG_PATH="$d/state/openclaw.json" NO_COLOR=1 COLUMNS=140 node "$cli" doctor --non-interactive 2>&1) | grep -B3 -A8 -E 'Memory system not found|Optional workspace MEMORY'
echo "== $label / doctor --lint, the same state:"
(cd "$d" && env -u CLAUDECODE HOME="$d" OPENCLAW_STATE_DIR="$d/state" OPENCLAW_CONFIG_PATH="$d/state/openclaw.json" node "$cli" doctor --lint --only core/doctor/workspace-suggestions --severity-min info --json 2>/dev/null) | jq -c '.findings[] | {message, fixHint}'
rm -rf "$d"
