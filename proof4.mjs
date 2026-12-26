// usage: node proof.mjs <label> <openclaw package root> <port> [MB=45] [appends per second=5]
// A throwaway gateway with keyword-only session memory. One long chat is indexed, then it goes quiet for 30 s
// (the index pass starts), and gets small messages for BURST seconds while the pass reads it. A marker message
// written before the pass shows when the index holds it. Scenario "warm": the chat was indexed by this process.
// Scenario "restart": the gateway restarted since.
import { spawn } from "node:child_process"; import fs from "node:fs"; import path from "node:path"; import os from "node:os";
import { DatabaseSync } from "node:sqlite"; import { pathToFileURL } from "node:url";
const [label, root, port, mb = "45", rate = "5"] = process.argv.slice(2);
const only = process.env.SCENARIOS?.split(",") ?? ["warm", "restart"]; const maxWait = +(process.env.MAX_WAIT ?? 240); const burstSecs = +(process.env.BURST ?? 20);
const D = fs.mkdtempSync(path.join(os.tmpdir(), "oc-")); const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
fs.mkdirSync(path.join(D, "ws")); fs.mkdirSync(path.join(D, "state"));
const cfg = { gateway: { mode: "local", port: +port, auth: { mode: "token", token: "throwaway" } },
  agents: { defaults: { workspace: path.join(D, "ws") } },
  memory: { search: { enabled: true, provider: "none", sources: ["memory", "sessions"], experimental: { sessionMemory: true } } } };
fs.writeFileSync(path.join(D, "cfg.json"), JSON.stringify(cfg));
const env = { ...process.env, OPENCLAW_STATE_DIR: path.join(D, "state"), OPENCLAW_CONFIG_PATH: path.join(D, "cfg.json"), OPENCLAW_GATEWAY_TOKEN: "throwaway", OPENCLAW_LOG_LEVEL: "debug" };
for (const k of Object.keys(env)) if (/^CLAUDE_CODE_REMOTE|_proxy$/i.test(k)) delete env[k];
Object.assign(process.env, { OPENCLAW_STATE_DIR: env.OPENCLAW_STATE_DIR, OPENCLAW_CONFIG_PATH: env.OPENCLAW_CONFIG_PATH });
for (const k of Object.keys(process.env)) if (/_proxy$/i.test(k)) delete process.env[k];
const { GatewayClient } = await import(pathToFileURL(path.join(root, "dist/plugin-sdk/gateway-runtime.js")));
const logFile = path.join(D, "gw.log"); let gw, client;
const say = (m) => console.log(`[${label}] ${m}`);
const log = () => fs.readFileSync(logFile, "utf8");
const fails = () => (log().match(/session update failed:[^\n"\x1b]*/g) ?? []);
async function up() {
  const at = fs.existsSync(logFile) ? log().length : 0;
  gw = spawn(process.execPath, [path.join(root, "openclaw.mjs"), "gateway", "run", "--port", port], { env, stdio: ["ignore", fs.openSync(logFile, "a"), fs.openSync(logFile, "a")] });
  for (let i = 0; i < 180; i++) { try { if ((await fetch(`http://127.0.0.1:${port}/health`)).ok) break; } catch {} await sleep(500); }
  for (let i = 0; i < 40 && !log().slice(at).includes("startup restart resume"); i++) await sleep(500);
  await new Promise((resolve, reject) => { client = new GatewayClient({ url: `ws://127.0.0.1:${port}`, token: "throwaway", role: "operator", scopes: ["operator.admin", "operator.read", "operator.write"], onHelloOk: resolve, onConnectError: reject }); client.start(); setTimeout(() => reject(new Error("no hello")), 30000); });
}
async function down() { client.stop?.(); const old = gw; await new Promise((r) => { const timer = setTimeout(() => old.kill("SIGKILL"), 60000); old.once("exit", () => { clearTimeout(timer); r(); }); old.kill("SIGTERM"); }); }
const key = "agent:main:busy"; const inject = (message) => client.request("chat.inject", { sessionKey: key, message });
const indexDb = path.join(env.OPENCLAW_STATE_DIR, "agents/main/agent/openclaw-agent.sqlite");
function indexed(marker) {
  try { const db = new DatabaseSync(indexDb, { readOnly: true, timeout: 4000 }); try { return !!db.prepare("select 1 from memory_index_chunks where text like ? limit 1").get(`%${marker}%`); } finally { db.close(); } } catch { return false; }
}
async function until(marker, secs) { const t = Date.now(); while (Date.now() - t < secs * 1000) { if (indexed(marker)) return (Date.now() - t) / 1000; await sleep(500); } return undefined; }
await up(); say(`${JSON.parse(fs.readFileSync(path.join(root, "package.json"))).version}, node ${process.version}, ${mb} MB chat, ${rate} messages/s`);
await client.request("sessions.create", { key, agentId: "main" });
const search = () => client.request("tools.invoke", { name: "memory_search", args: { query: "warm up" }, sessionKey: key, agentId: "main" }).then((r) => { if (!r.ok) say(`search: ${JSON.stringify(r.error)}`); }, (e) => say(`search: ${e.message}`));
await search();
const words = Array.from({ length: 5000 }, (_, i) => `term${(i * 7919) % 99991}`);
const N = Math.ceil((+mb * 1024) / 100);
for (let i = 0; i < N; i++) { let s = `Report ${i}.\n`; for (let k = i * 13; s.length < 100 * 1024; k++) s += words[k % 5000] + (k % 12 ? " " : ".\n"); await inject(s); }
await inject("marker-zero"); const first = await until("marker-zero", 240); say(`first index, chat quiet: marker searchable after ${first?.toFixed(1)} s`);
for (const scenario of only) {
  if (scenario === "restart") { await down(); await up(); await search(); await sleep(5000); }
  const before = fails().length; const marker = `marker-${scenario}-${Date.now()}`; await inject(marker); const t = Date.now();
  // The pass starts 30 s after the last message. Messages then arrive for BURST seconds, like one agent turn.
  const at0 = log().length; const foundP = until(marker, maxWait); while (Date.now() - t < 60000 && !/sync: indexing session files/.test(log().slice(at0).replace(/\x1b\[[0-9;]*m/g, ""))) await sleep(20);
  say(`${scenario}: the index pass started ${((Date.now() - t) / 1000).toFixed(1)} s after the message`); let n = 0, errors = 0; const end = Date.now() + burstSecs * 1000;
  const burst = (async () => { while (Date.now() < end) { await inject(`Step ${++n} done.`).catch((e) => { if (!errors++) say(`inject: ${e.message}`); }); await sleep(1000 / +rate); } })();
  const took = await foundP; const foundAt = took; await burst; const later = `later-${marker}`; await inject(later); const lt = await until(later, 240);
  say(`${scenario}: ${n} messages in ${burstSecs} s from the start of the read; marker ${took === undefined ? `NOT searchable after ${((Date.now() - t) / 1000).toFixed(0)} s` : `searchable after ${took.toFixed(1)} s`}; failed updates ${fails().length - before}`); say(`${scenario}: message sent after the read searchable after ${lt?.toFixed(1)} s (next update)`);
  for (const f of new Set(fails().slice(before))) say(`  log: ${f}`);
}
await down(); say(`state ${D}`); process.exit(0);
