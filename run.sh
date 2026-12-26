#!/usr/bin/env bash
# run.sh <openclaw command...>: A2A bindings and agents changed while the Gateway runs, on a throwaway state dir.
OC=("$@"); here=$(cd "$(dirname "$0")" && pwd)
export OPENCLAW_STATE_DIR=$(mktemp -d)
export NO_COLOR=1 OPENCLAW_CONFIG_PATH=$OPENCLAW_STATE_DIR/openclaw.json OPENCLAW_GATEWAY_TOKEN=throwaway-gw-token
unset "${!CLAUDE_CODE_REMOTE@}"
cat > "$OPENCLAW_CONFIG_PATH" <<JSON
{"gateway":{"mode":"local","port":19801,"auth":{"mode":"token","token":"throwaway-gw-token"}},
 "models":{"mode":"merge","providers":{"stub":{"baseUrl":"http://127.0.0.1:19802/v1","apiKey":"stub","api":"openai-completions",
   "models":[{"id":"main-model","name":"main-model","input":["text"]},{"id":"helper-model","name":"helper-model","input":["text"]}]}}},
 "agents":{"ownership":"explicit","defaults":{"model":{"primary":"stub/main-model"},"systemAgent":{"agentId":"main"}},"entries":{"main":{},"helper":{"model":{"primary":"stub/helper-model"}}}},
 "channels":{"a2a":{"enabled":true,"replyTimeoutMs":30000,"peers":{"peer-a":{"token":"throwaway-peer-token"}}}}}
JSON
python3 "$here/stub.py" & stub=$!
"${OC[@]}" gateway run --port 19801 > "$OPENCLAW_STATE_DIR/gw.log" 2>&1 & gw=$!
trap 'kill $gw $stub 2>/dev/null; wait 2>/dev/null' EXIT TERM
echo "state $OPENCLAW_STATE_DIR" >&2
rpc() { curl -sS -m 60 http://127.0.0.1:19801/a2a/v1 -H "Authorization: Bearer throwaway-peer-token" -H "Content-Type: application/json" -d "$1"; }
send() {
  local out; out=$(rpc '{"jsonrpc":"2.0","id":"r","method":"SendMessage","params":{"message":{"messageId":"'"$1"'","contextId":"ctx-1","role":"ROLE_USER","parts":[{"text":"hello"}]}}}')
  local id; id=$(jq -r '.result.task.id // .result.id // empty' <<<"$out" 2>/dev/null)
  [ -n "$id" ] || { echo "no task: $out"; return; }
  for _ in $(seq 8); do
    grep -o 'answered by agent [a-z]*' <<<"$out" | head -1 | grep . && return
    sleep 4; out=$(rpc '{"jsonrpc":"2.0","id":"g","method":"GetTask","params":{"id":"'"$id"'"}}')
  done
  echo "no answer: $out"
}
for _ in $(seq 120); do grep -q "starting account" "$OPENCLAW_STATE_DIR/gw.log" && break; sleep 1; done
sleep 10
card() { curl -sS -m 30 http://127.0.0.1:19801/.well-known/agent-card.json | jq -c '[.skills[].id]'; }
patch() { echo "$1" | "${OC[@]}" config patch --stdin ${2:+"$2" "$3"} 2>&1; sleep 5; }
"${OC[@]}" --version
echo "gateway pid: $gw"
echo "before the binding:        $(send m1)"
echo "agent card skills:         $(card)"
patch '{"bindings":[{"agentId":"helper","match":{"channel":"a2a","peer":{"kind":"direct","id":"peer-a:ctx-1"}}}]}'
"${OC[@]}" agents list --bindings 2>&1 | grep -E 'a2a'
echo "after adding the binding:  $(send m2)"
patch '{"bindings":[]}' --replace-path bindings
echo "after removing it:         $(send m3)"
patch '{"agents":{"entries":{"scout":{}}}}'
echo "agent card after adding agent scout: $(card)"
kill -0 $gw && echo "gateway pid $gw still running"
echo "--- gateway log ---"; grep -E 'config change detected|config source revision|config hot reload|restarting a2a|starting account|gateway restart' "$OPENCLAW_STATE_DIR/gw.log" | sed -E 's/^[0-9T:.+-]+ //'
