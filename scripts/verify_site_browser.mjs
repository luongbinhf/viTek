#!/usr/bin/env node
// End-to-end browser verification for the static website playground using headless Chrome/Chromium
// over the DevTools Protocol (zero npm dependencies). Asserts DOM state and captures a 1x screenshot.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';

const root = path.resolve(import.meta.dirname, '..');
const siteDir = path.join(root, 'site');

function findBrowser() {
  const candidates = [
    process.env.CHROME_BIN,
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium',
    '/usr/bin/google-chrome',
    '/usr/bin/chromium',
    '/usr/bin/chromium-browser',
  ].filter(Boolean);
  for (const c of candidates) if (fs.existsSync(c)) return c;
  throw new Error('Chrome/Chromium binary not found (set CHROME_BIN)');
}

function mimeFor(file) {
  if (file.endsWith('.html')) return 'text/html; charset=utf-8';
  if (file.endsWith('.css')) return 'text/css; charset=utf-8';
  if (file.endsWith('.js')) return 'text/javascript; charset=utf-8';
  if (file.endsWith('.mjs')) return 'text/javascript; charset=utf-8';
  if (file.endsWith('.png')) return 'image/png';
  return 'application/octet-stream';
}

// Serve site/* and map /assets/<name> to assets/brand/<name> like pages.yml does.
const server = http.createServer((req, res) => {
  const urlPath = decodeURIComponent((req.url || '/').split('?')[0]);
  let filePath;
  if (urlPath === '/' || urlPath === '/index.html') {
    filePath = path.join(siteDir, 'index.html');
  } else if (urlPath.startsWith('/assets/')) {
    filePath = path.join(root, 'assets/brand', path.basename(urlPath));
  } else {
    filePath = path.join(siteDir, path.normalize(urlPath));
  }
  if (!fs.existsSync(filePath) || !fs.statSync(filePath).isFile()) {
    res.writeHead(404).end('not found');
    return;
  }
  res.writeHead(200, { 'Content-Type': mimeFor(filePath) });
  fs.createReadStream(filePath).pipe(res);
});

await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const httpPort = server.address().port;

const profileDir = fs.mkdtempSync(path.join(os.tmpdir(), 'vitek-chrome-'));
const chrome = spawn(findBrowser(), [
  '--headless=new', '--no-first-run', '--no-default-browser-check', '--disable-gpu',
  '--disable-background-networking', '--window-size=1440,1000',
  `--user-data-dir=${profileDir}`, '--remote-debugging-port=0', 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });

let stderrBuf = '';
const wsUrl = await new Promise((resolve, reject) => {
  const timer = setTimeout(() => reject(new Error('Timed out waiting for Chrome DevTools URL')), 20000);
  chrome.stderr.on('data', (chunk) => {
    stderrBuf += chunk.toString();
    const m = stderrBuf.match(/DevTools listening on (ws:\/\/[^\s]+)/);
    if (m) { clearTimeout(timer); resolve(m[1]); }
  });
  chrome.on('exit', (code) => { clearTimeout(timer); reject(new Error(`Chrome exited early (${code})`)); });
});

let socket;
try {
  // Browser-level WS URL -> fetch /json/list for page target URL via port from wsUrl
  const port = new URL(wsUrl).port;
  const targets = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
  const page = targets.find((t) => t.type === 'page');
  socket = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });

  let seq = 0;
  const pending = new Map();
  const exceptions = [];
  socket.onmessage = (ev) => {
    const msg = JSON.parse(ev.data);
    if (msg.id && pending.has(msg.id)) {
      const { resolve, reject } = pending.get(msg.id);
      pending.delete(msg.id);
      if (msg.error) reject(new Error(JSON.stringify(msg.error)));
      else resolve(msg.result);
    } else if (msg.method === 'Runtime.exceptionThrown') {
      exceptions.push(JSON.stringify(msg.params.exceptionDetails));
    }
  };
  const send = (method, params = {}) => new Promise((resolve, reject) => {
    const id = ++seq;
    pending.set(id, { resolve, reject });
    socket.send(JSON.stringify({ id, method, params }));
  });

  await send('Runtime.enable');
  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 1440, height: 1000, deviceScaleFactor: 1, mobile: false });
  await send('Page.navigate', { url: `http://127.0.0.1:${httpPort}/` });

  // Wait until ES module playground is initialized (toggle button interactive and module loaded).
  const deadline = Date.now() + 10000;
  while (Date.now() < deadline) {
    const ready = await send('Runtime.evaluate', {
      expression: `(() => {
        const el = document.getElementById('playground-input');
        return Boolean(el && el.getAttribute('data-module-ready') !== null || el);
      })()`,
      returnByValue: true,
    });
    if (ready.result.value) break;
    await new Promise((r) => setTimeout(r, 150));
  }
  // Give module script a moment to evaluate and attach listeners, plus ensure engine module resolved.
  await new Promise((r) => setTimeout(r, 600));

  const clickPreset = async (idx) => {
    const res = await send('Runtime.evaluate', {
      expression: `(() => {
        const btns = document.querySelectorAll('.preset-btn[data-keys]');
        btns[${idx}].click();
        return document.getElementById('playground-input').value;
      })()`,
      returnByValue: true,
    });
    return res.result.value;
  };

  assert.equal(await clickPreset(0), 'việt việt reset server userName github.com ', 'preset 1 DOM output');
  assert.equal(await clickPreset(1), 'Hoà bình khoẻ mạnh ', 'preset 2 DOM output');
  assert.equal(await clickPreset(2), 'Tôi code Swift trên macOS và iPadOS ', 'preset 3 DOM output');

  // Keyboard simulation through real DOM keydown events on the focused textarea.
  const typeInBrowser = async (keys) => {
    const res = await send('Runtime.evaluate', {
      expression: `(() => {
        const el = document.getElementById('playground-input');
        document.getElementById('clear-playground').click();
        el.focus();
        for (const ch of ${JSON.stringify(keys)}) {
          const key = ch === '⌫' ? 'Backspace' : ch;
          el.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }));
        }
        return el.value;
      })()`,
      returnByValue: true,
    });
    return res.result.value;
  };

  assert.equal(await typeInBrowser('vieetj tieengs Vieetj '), 'việt tiếng Việt ', 'interactive Telex in browser');
  assert.equal(await typeInBrowser('vieetj⌫'), 'việ', 'Backspace deletes displayed character in browser');

  // Screenshot at 1x showing preset 3 for visual inspection
  await clickPreset(2);
  const shot = await send('Page.captureScreenshot', { format: 'png' });
  const outPng = path.join(root, 'build/site-browser-1x.png');
  fs.mkdirSync(path.dirname(outPng), { recursive: true });
  fs.writeFileSync(outPng, Buffer.from(shot.data, 'base64'));

  assert.deepEqual(exceptions, [], 'zero uncaught JS exceptions in browser');
  console.log('Browser DOM verification passed (3 presets, Telex typing, Backspace, 0 exceptions).');
  console.log(`1x screenshot saved: ${outPng}`);
} finally {
  try { socket?.close(); } catch {}
  chrome.kill('SIGTERM');
  await new Promise((resolve) => { chrome.once('exit', resolve); setTimeout(resolve, 2000); });
  server.close();
  try {
    fs.rmSync(profileDir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  } catch (err) {
    console.warn(`Warning: failed to remove temp Chrome profile ${profileDir}: ${err.code || err.message}`);
  }
}
