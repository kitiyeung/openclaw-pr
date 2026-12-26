// The shipped SDK entry streamSessionEntry with onTranscriptMessage, while an already-read user row gets its model prompt.
import fs from "node:fs"; import os from "node:os"; import path from "node:path";
const D = fs.mkdtempSync(path.join(os.tmpdir(), "ocr-")); process.env.OPENCLAW_STATE_DIR = D;
const acc = await import("./src/config/sessions/session-accessor.js");
const { readActiveTranscriptEntryAnchor } = await import("./src/config/sessions/session-accessor.sqlite-transcript-admitted-read.js");
const { capturePreparedTranscriptModelPromptProjection } = await import("./src/config/sessions/session-message-rewrite.js");
const { streamSessionEntry } = await import(process.argv[2]!);
const scope = { agentId: "main", sessionId: "raw", sessionKey: "agent:main:chat:raw", storePath: path.join(D, "agents/main/sessions/sessions.json") };
await acc.upsertSessionEntryCore(scope, { sessionId: "raw", updatedAt: 1 });
const N = 600; const text = (i: number) => `m${i} ` + "x".repeat(100_000);
for (let s = 0; s < N; s += 50) await acc.persistSessionTranscriptTurn(scope, { messages: Array.from({ length: 50 }, (_, k) => ({ eventId: `row-${s + k}`, message: { role: "user", content: text(s + k), timestamp: 1_700_000_000_000 + s + k } })), touchSessionEntry: true, updateMode: "none" } as never);
const run = async (at?: number) => { const got: any[] = []; let resets = 0; let pages = 0; let wrote: Promise<unknown> | undefined;
  const t = Date.now(); await streamSessionEntry(scope.sessionKey, { ...scope, onTranscriptMessage: (m: unknown) => got.push(m) } as never, { onReset: () => { resets++; }, onPage: () => { pages++; if (at !== undefined && pages === at) wrote = capturePreparedTranscriptModelPromptProjection(readActiveTranscriptEntryAnchor({ ...scope, entryId: "row-0" } as never)!, text(0), () => {}); } } as never);
  await wrote; return { ms: Date.now() - t, pages, resets, messages: got.length, firstHasPrompt: got[0]?.__openclaw?.modelPromptProjection !== undefined }; };
console.log("quiet:                    ", JSON.stringify(await run())); console.log("prompt recorded on page 2:", JSON.stringify(await run(2))); process.exit(0);
