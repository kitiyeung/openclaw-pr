# R holds env.sh, config.json, the stub model and look.mjs; STABLE is `npm install openclaw@2026.12.21`; HEAD is a checkout with `pnpm build`
. $R/env.sh; STABLE=$R/../stable/node_modules/openclaw HEAD=$R/../openclaw
say(){ echo "$(date -u +%H:%M:%S) $*"; }
box(){ docker -H unix:///var/run/docker.sock ps --format '{{.ID}} {{.Names}}, {{.Status}}' --filter name=sbx-browser; }
up(){ OC=$1/openclaw.mjs; (cd $1; exec setsid env DOCKER_HOST=${DH:-unix:///var/run/docker.sock} node $OC gateway run > $R/gw.log 2>&1) & for i in $(seq 90); do curl -sf http://127.0.0.1:19801/health >/dev/null && break; sleep 1; done; GWPID=$(pgrep -f "$OC gateway run|openclaw-gateway" | head -1); say "Gateway is up: $(node $OC --version)"; }
down(){ local p; for p in $(pgrep -f "openclaw.mjs gateway run|openclaw-gateway"); do kill -TERM $p 2>/dev/null; done; for i in $(seq 40); do pgrep -f "openclaw.mjs gateway run|openclaw-gateway" >/dev/null || break; sleep 1; done; say "Gateway stopped"; }
turn(){ node $OC agent --agent $1 --session-key agent:$1:main --message "OPEN-PAGE http://172.18.0.1:19803/order.html?$RANDOM" --json > $R/turn.out 2>&1; say "$1 is asked to open a page (exit $?): $(grep -A5 '"toolSummary"' $R/turn.out | tr -d ' \n' | grep -o '"calls":[0-9]*,"tools":[^]]*\],"failures":[0-9]*'); browser: $(box)"; }
pane3(){ say "open the Desktop pane in the chat of $1"; node $R/desktop-global-window-look.mjs $1 $2 $R/shots; }
docker context use default >/dev/null 2>&1; docker ps -aq --filter name=openclaw-sbx | xargs -r docker rm -f >/dev/null; rm -rf $R/state; cp $R/desktop-global-window-config.json $R/config.live.json
echo "== 6. The Desktop window of a global chat, two agents, Host Desktop on"
up $HEAD
node $OC agent --agent agent-a --message "OPEN-PAGE http://172.18.0.1:19803/order.html?$RANDOM" --json > $R/turn.out 2>&1; say "agent-a is asked to open a page (exit $?); browser: $(box)"
node $R/desktop-global-window.mjs agent-a $R/shots
down
echo; echo "== 7. The Gateway reaches Docker through a TCP endpoint, Host Desktop off"
node $OC config set desktop.host.enabled false >/dev/null 2>&1; docker ps -aq --filter name=openclaw-sbx | xargs -r docker rm -f >/dev/null; cp $R/config.live.json $R/config-off.json; rm -rf $R/state; cp $R/config-off.json $R/config.live.json
DH=tcp://127.0.0.1:2375; up $HEAD; node $OC agent --agent agent-a --message "OPEN-PAGE http://172.18.0.1:19803/order.html?$RANDOM" --json > $R/turn.out 2>&1; say "agent-a is asked to open a page (exit $?); browser: $(box)"; pane3 agent-a 83-remote-docker-browser-runs
docker rm -f openclaw-sbx-browser-shared >/dev/null; say "the browser is removed: '$(box)'"; pane3 agent-a 84-remote-docker-no-browser
down
