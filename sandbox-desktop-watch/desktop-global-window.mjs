// Opens Desktop in the global chat of one agent, follows its new-window link and chooses the sandbox browser there; then opens the link of the earlier head, which names no agent. node window.mjs <agent> <picture folder>
import { createRequire } from "node:module";
const { chromium } = createRequire("/opt/node22/lib/node_modules/")("playwright");
const [,, agent, dir] = process.argv, B = "http://127.0.0.1:19801", T = "#token=throwaway-gw-token";
const b = await chromium.launch(); const ctx = await b.newContext({viewport:{width:1600,height:900},deviceScaleFactor:2});
const watch = (p, n) => { const calls = {}; p.on("websocket", ws => { if (ws.url().includes("desktop/observe")) return;
  ws.on("framesent", f => { try { const j = JSON.parse(String(f.payload)); if (/^(desktop\.observe|environments\.session\.status|sessions\.describe)$/.test(j.method) && n) { calls[j.id] = j.method; console.log(`  ${n} call    ${j.method} ${JSON.stringify(j.params)}`); } } catch {} });
  ws.on("framereceived", f => { try { const j = JSON.parse(String(f.payload)), m = calls[j.id]; if (!m) return; const q = j.payload;
    console.log(`  ${n} result  ${m} ` + (j.ok ? JSON.stringify(m === "desktop.observe" ? {transport:q.transport,control:q.control} : m === "sessions.describe" ? {key:q.session?.key,agentId:q.session?.agentId} : {sandboxBrowser:q.sandboxBrowser?.environment?.id ?? null}) : "ERROR " + j.error.message)); } catch {} }); }); };
const canvas = q => q.locator(".desktop-stage canvas").first(), btn = q => q.locator('button[aria-label="Sandbox browser"]:visible').first();
const show = async (q, n, pic) => { await canvas(q).waitFor({timeout:15000}).catch(() => {}); await q.waitForTimeout(2500); console.log(`  ${n} shows   ` + (await canvas(q).count() ? `${await btn(q).getAttribute("aria-pressed") === "true" ? "the sandbox browser" : "Host Desktop"}; Sandbox browser button: ${await btn(q).isEnabled() ? "offered" : "not offered"}` : (await q.locator("openclaw-desktop-panel").first().innerText()).replace(/\s+/g," "))); if (pic) await q.screenshot({path:`${dir}/${pic}.png`}); };
const p = await ctx.newPage(); watch(p, "pane  "); await p.goto(`${B}/chat/${agent}${T}`); await p.waitForTimeout(3500);
if (!(await p.locator(".desktop-stage, openclaw-desktop-panel").count())) await p.keyboard.press("Control+Alt+Shift+D"); await show(p, "pane  ", "79-global-chat-pane");
const link = await p.locator('a[href*="/focus/desktop"]').first().getAttribute("href"); console.log("  new-window link: " + link);
const w = await ctx.newPage(); watch(w, "window"); await w.setViewportSize({width:1280,height:800}); await w.goto(B + link + T); await show(w, "window", "80-global-window-host-desktop");
await btn(w).click(); await show(w, "window", "81-global-window-sandbox-browser"); await btn(w).click(); await show(w, "window");
const old = link.split("?")[0]; console.log("  the same link as the earlier head builds it: " + old);
const o = await ctx.newPage(); watch(o, "old   "); await o.setViewportSize({width:1280,height:800}); await o.goto(B + old + T); await show(o, "old   ", "82-global-window-earlier-link"); await b.close();
