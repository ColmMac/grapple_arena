// node tests/ui_preview.js [name] ...  : pictures of the pages that `lune run tests/ui_preview` wrote to build/ui
// Uses a headless Chromium that Playwright has put on this computer; no packages needed.
const fs = require('fs'), os = require('os'), path = require('path');
const { spawn } = require('child_process');
const dir = path.join(__dirname, '../build/ui');
const only = process.argv.slice(2);
const base = path.join(process.env.LOCALAPPDATA || path.join(os.homedir(), '.cache'), 'ms-playwright');
const find = (at) => {
  for (const entry of fs.existsSync(at) ? fs.readdirSync(at, { withFileTypes: true }) : []) {
    const full = path.join(at, entry.name);
    if (entry.isDirectory()) { const hit = find(full); if (hit) return hit; }
    else if (/^(chrome-)?headless[-_]shell(\.exe)?$/.test(entry.name)) return full;
  }
};
const browser = fs.existsSync(base) && fs.readdirSync(base).filter((n) => n.startsWith('chromium_headless_shell')).sort().map((n) => find(path.join(base, n))).pop();
if (!browser) { console.log('No headless Chromium found; open build/ui/*.html in a browser instead.'); process.exit(0); }

(async () => {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'ui-preview-'));
  const child = spawn(browser, ['--remote-debugging-port=0', `--user-data-dir=${profile}`, '--allow-file-access-from-files', '--hide-scrollbars', 'about:blank']);
  const address = await new Promise((done, fail) => {
    child.stderr.on('data', (text) => { const m = /ws:\/\/\S+/.exec(text); if (m) done(m[0]); });
    child.once('exit', () => fail(new Error('the browser did not start')));
  });
  const socket = new WebSocket(address);
  await new Promise((done) => (socket.onopen = done));
  let last = 0;
  const waiting = new Map(), loaded = new Map();
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    if (message.id) { waiting.get(message.id)(message.result || {}); waiting.delete(message.id); }
    else if (message.method === 'Page.loadEventFired') loaded.get(message.sessionId)?.();
  };
  const call = (method, params = {}, sessionId) => new Promise((done) => { waiting.set(++last, done); socket.send(JSON.stringify({ id: last, method, params, sessionId })); });
  const names = fs.readdirSync(dir).filter((n) => n.endsWith('.html') && (!only.length || only.some((o) => n.includes(o))));
  const shoot = async () => {
    const { targetId } = await call('Target.createTarget', { url: 'about:blank' });
    const { sessionId } = await call('Target.attachToTarget', { targetId, flatten: true });
    await call('Page.enable', {}, sessionId);
    for (let name; (name = names.pop()); ) {
      const file = path.join(dir, name);
      const [, width, height] = /width:(\d+)px;height:(\d+)px/.exec(fs.readFileSync(file, 'utf8'));
      const deviceScaleFactor = width < 1000 ? 2 : 1; // phones have more pixels than units
      await call('Emulation.setDeviceMetricsOverride', { width: +width, height: +height, deviceScaleFactor, mobile: false }, sessionId);
      const done = new Promise((ok) => loaded.set(sessionId, ok));
      await call('Page.navigate', { url: 'file:///' + file.replace(/\\/g, '/') }, sessionId);
      await done;
      await call('Runtime.evaluate', { expression: 'document.fonts.ready.then(() => 1)', awaitPromise: true }, sessionId);
      const { data } = await call('Page.captureScreenshot', { format: 'png' }, sessionId);
      fs.writeFileSync(file.replace('.html', '.png'), Buffer.from(data, 'base64'));
    }
  };
  await Promise.all([1, 2, 3, 4].map(shoot));
  const gone = new Promise((done) => child.once('exit', done));
  call('Browser.close');
  await gone;
  // Windows lets go of the files a moment after the program has ended; a folder left in the temp folder does no harm
  try { fs.rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 }); } catch {}
  process.exit(0);
})();
