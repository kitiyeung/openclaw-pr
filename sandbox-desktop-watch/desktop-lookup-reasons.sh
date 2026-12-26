# R holds env.sh, config.json, the stub model and look.mjs; STABLE is `npm install openclaw@2026.12.21`; HEAD is a checkout with `pnpm build`
. $R/env.sh; STABLE=$R/../stable/node_modules/openclaw HEAD=$R/../openclaw
say(){ echo "$(date -u +%H:%M:%S) $*"; }
box(){ docker -H unix:///var/run/docker.sock ps --format '{{.ID}} {{.Names}}, {{.Status}}' --filter name=sbx-browser; }
up(){ OC=$1/openclaw.mjs; (cd $1; exec setsid env DOCKER_HOST=${DH:-unix:///var/run/docker.sock} node $OC gateway run > $R/gw.log 2>&1) & for i in $(seq 90); do curl -sf http://127.0.0.1:19801/health >/dev/null && break; sleep 1; done; GWPID=$(pgrep -f "$OC gateway run|openclaw-gateway" | head -1); say "Gateway is up: $(node $OC --version)"; }
down(){ local p; for p in $(pgrep -f "openclaw.mjs gateway run|openclaw-gateway"); do kill -TERM $p 2>/dev/null; done; for i in $(seq 40); do pgrep -f "openclaw.mjs gateway run|openclaw-gateway" >/dev/null || break; sleep 1; done; say "Gateway stopped"; }
turn(){ node $OC agent --agent $1 --session-key agent:$1:main --message "OPEN-PAGE http://172.18.0.1:19803/order.html?$RANDOM" --json > $R/turn.out 2>&1; say "$1 is asked to open a page (exit $?): $(grep -A5 '"toolSummary"' $R/turn.out | tr -d ' \n' | grep -o '"calls":[0-9]*,"tools":[^]]*\],"failures":[0-9]*'); browser: $(box)"; }
pane(){ say "open the Desktop pane in the chat of $1"; node $R/look.mjs $1 $2 $R/shots $3; }
pane3(){ say "open the Desktop pane in the chat of $1"; node $R/desktop-global-window-look.mjs $1 $2 $R/shots; }
docker ps -aq --filter name=openclaw-sbx | xargs -r docker rm -f >/dev/null; rm -rf $R/state; cp $R/config.json $R/config.live.json
echo "== 8. A paused container that only has the name of the sandbox browser, Host Desktop off"
up $HEAD; turn agent-a; docker rm -f openclaw-sbx-browser-shared >/dev/null
docker run -d --name openclaw-sbx-browser-shared --entrypoint sleep openclaw-sandbox:trixie-slim infinity >/dev/null; docker pause openclaw-sbx-browser-shared >/dev/null; say "an unrelated container: $(box)"
pane3 agent-a 85-paused-unrelated-container
docker rm -f openclaw-sbx-browser-shared >/dev/null; turn agent-a
docker pause openclaw-sbx-browser-shared >/dev/null; say "the agent's own browser: $(box)"; pane3 agent-a 86-paused-own-browser
docker unpause openclaw-sbx-browser-shared >/dev/null; pane3 agent-a x-unpaused
down
echo; echo "== 9. The Gateway runs in a container (host networking); a sandbox folder goes missing"
docker ps -aq --filter name=openclaw-sbx | xargs -r docker rm -f >/dev/null; rm -rf $R/state; mkdir -p $R/state $R/ws-a $R/ws-b; cp $R/config.json $R/config.live.json
OC=$HEAD/openclaw.mjs
docker run -d --init --name gateway-in-container --network host --user 0:0 --entrypoint /opt/node24/bin/node -w $HEAD -v /opt/node24:/opt/node24:ro -v $HEAD:$HEAD -v $R:$R -v /var/run/docker.sock:/var/run/docker.sock -v /usr/bin/docker:/usr/bin/docker:ro \
 -e PATH=/opt/node24/bin:/usr/bin:/bin -e HOME=$HOME -e OPENCLAW_STATE_DIR -e OPENCLAW_CONFIG_PATH -e OPENCLAW_GATEWAY_TOKEN -e DOCKER_HOST=unix:///var/run/docker.sock openclaw-sandbox-browser:trixie-slim $OC gateway run >/dev/null
for i in $(seq 90); do curl -sf http://127.0.0.1:19801/health >/dev/null && break; sleep 1; done; say "Gateway is up in container $(docker ps --format '{{.Names}}' --filter name=gateway-in-container)"
turn agent-a
F=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/workspace"}}{{.Source}}{{end}}{{end}}' openclaw-sbx-browser-shared); say "the browser's workspace folder: $F"
pane3 agent-a x-container-ok
mv $F $F.aside; say "the folder is moved away; browser: $(box)"; pane3 agent-a 87-missing-sandbox-folder
docker logs gateway-in-container 2>&1 | grep "sandbox browser lookup failed" | tail -1 | cut -c1-260
rm -rf $F; mv $F.aside $F; say "the folder is back"; pane3 agent-a 88-folder-restored
docker logs gateway-in-container > $R/gwc.log 2>&1; docker rm -f gateway-in-container >/dev/null; say "Gateway stopped"
