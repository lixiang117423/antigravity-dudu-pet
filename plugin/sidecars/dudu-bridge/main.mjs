import { existsSync, mkdirSync, readFileSync, renameSync, statSync, watch, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { Response, SidecarApp } from 'sidecar_sdk';

const dataDir =
  process.env.PLUGIN_DATA?.trim() ||
  join(homedir(), '.gemini', 'antigravity', 'plugin_data', 'antigravity-dudu-pet');
mkdirSync(dataDir, { recursive: true });

const jumpFile = join(dataDir, 'jump_request.json');
const statusFile = join(dataDir, 'bridge_status.json');
const webHtmlPath = new URL('./web/index.html', import.meta.url);

let latestJump = { seq: 0, conversationId: '', title: '', ts: '' };
let lastJumpMtime = 0;
let lastAckedSeq = 0;
const waiters = new Set();

function writeStatusFile() {
  const tmpFile = join(dataDir, `bridge_status.tmp.${process.pid}.json`);
  const payload = {
    connected: waiters.size > 0,
    waiters: waiters.size,
    lastAckedSeq,
    updatedAt: new Date().toISOString(),
  };
  try {
    writeFileSync(tmpFile, JSON.stringify(payload, null, 2), 'utf8');
    renameSync(tmpFile, statusFile);
  } catch {
    // ignore transient write errors
  }
}

function flushWaiters(jump) {
  if (waiters.size === 0) return;
  const list = [...waiters];
  waiters.clear();
  for (const w of list) {
    clearTimeout(w.timer);
    w.resolve({ ok: true, hasJump: true, ...jump });
  }
  writeStatusFile();
}

function checkJumpFile() {
  try {
    if (!existsSync(jumpFile)) return;
    const st = statSync(jumpFile);
    if (st.mtimeMs === lastJumpMtime) return;
    lastJumpMtime = st.mtimeMs;
    const raw = JSON.parse(readFileSync(jumpFile, 'utf8'));
    const seq = Number(raw?.seq || 0);
    const cid = String(raw?.conversationId || '').trim();
    if (seq > latestJump.seq && cid) {
      latestJump = {
        seq,
        conversationId: cid,
        title: String(raw?.title || '').trim(),
        ts: String(raw?.ts || ''),
      };
      flushWaiters(latestJump);
    }
  } catch {
    // ignore partial reads
  }
}

try {
  watch(dataDir, (_eventType, filename) => {
    if (!filename || filename === 'jump_request.json') {
      checkJumpFile();
    }
  });
} catch {
  // fallback polling still active
}
setInterval(checkJumpFile, 150);
setInterval(() => {
  if (waiters.size > 0) writeStatusFile();
}, 15000);
writeStatusFile();

function loadIndexHtml() {
  let html = readFileSync(webHtmlPath, 'utf8');
  if (!html.includes('/preload.js')) {
    html = html.replace('</head>', '  <script src="/preload.js"></script>\n</head>');
  }
  return html;
}

const app = new SidecarApp();

app.page('/', () => {
  return new Response(loadIndexHtml(), {
    contentType: 'text/html; charset=utf-8',
    headers: { 'Cache-Control': 'no-store, no-cache, must-revalidate' },
  });
});

app.api(
  '/api/next-jump',
  async (data) => {
    checkJumpFile();
    const since = Number(data?.since || 0);
    if (latestJump.seq > since && latestJump.conversationId) {
      return { ok: true, hasJump: true, ...latestJump };
    }
    return await new Promise((resolve) => {
      const entry = {
        resolve,
        timer: null,
      };
      entry.timer = setTimeout(() => {
        waiters.delete(entry);
        writeStatusFile();
        resolve({ ok: true, hasJump: false, seq: latestJump.seq });
      }, 18000);
      waiters.add(entry);
      writeStatusFile();
    });
  },
  'GET',
);

app.api(
  '/api/ack',
  (data) => {
    const seq = Number(data?.seq || 0);
    if (seq > lastAckedSeq) {
      lastAckedSeq = seq;
    }
    writeStatusFile();
    return { ok: true, lastAckedSeq };
  },
  'POST',
);

app.api(
  '/api/status',
  () => ({
    ok: true,
    connected: waiters.size > 0,
    waiters: waiters.size,
    lastAckedSeq,
    latestJump,
  }),
  'GET',
);

await app.run();
