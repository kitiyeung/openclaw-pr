// Opens the Desktop pane in one agent's chat, prints the Desktop calls and what the operator reads. node look.mjs <agent> <picture> <folder>
import { createRequire } from "node:module";
const { chromium } = createRequire("/opt/node22/lib/node_modules/")("playwright");
const [,, agent, name, dir, width="1280"] = process.argv;
const b = await chromium.launch(); const p = await (await b.newContext({viewport:{width:+width,height:860},deviceScaleFactor:2})).newPage();
const calls = {}, seen = new Set(); const print = l => { if (!seen.has(l)) { seen.add(l); console.log("  "+l); } };
p.on("websocket", ws => { if (ws.url().includes("desktop/observe")) { print("stream  /desktop/observe?token=<redacted> opened"); ws.on("framereceived", () => print("stream  viewer frames arrive")); return; }
  ws.on("framesent", f => { try { const j = JSON.parse(String(f.payload)); if (/^(desktop\.observe|environments\.session\.status)$/.test(j.method)) { calls[j.id] = j.method; print("call    "+j.method+" "+JSON.stringify(j.params)); } } catch {} });
  ws.on("framereceived", f => { try { const j = JSON.parse(String(f.payload)); const m = calls[j.id]; if (!m) return; const q = j.payload;
    print("result  "+m+" "+(j.ok ? JSON.stringify(m === "desktop.observe" ? {transport:q.transport,control:q.control,wsPath:"<redacted>"} : {sandboxBrowser:q.sandboxBrowser?.environment?.id ?? null}) : "ERROR "+j.error.message)); } catch {} }); });
await p.goto(`http://127.0.0.1:19801/chat?session=agent%3A${agent}%3Amain#token=throwaway-gw-token`); await p.waitForTimeout(3500);
if (!(await p.locator(".desktop-stage, openclaw-desktop-panel").count())) await p.keyboard.press("Control+Alt+Shift+D");
const canvas = p.locator(".desktop-stage canvas").first(), rec = p.getByRole("button",{name:"Reconnect"}).first();
await Promise.race([canvas.waitFor({timeout:20000}), rec.waitFor({timeout:20000})]).catch(()=>{});
await p.waitForTimeout(2500);
console.log("  pane    "+(await canvas.count() && await canvas.isVisible() ? "shows the sandbox browser, view-only" : "text: "+(await p.locator("openclaw-desktop-panel").first().innerText()).replace(/\s+/g," ")));
await p.screenshot({path:`${dir}/${name}.png`}); await b.close();
