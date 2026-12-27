import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const root = path.resolve(import.meta.dirname, '..');
const vectors = JSON.parse(fs.readFileSync(path.join(root, 'scripts/site_test_vectors.json'), 'utf8'));
const html = fs.readFileSync(path.join(root, 'site/index.html'), 'utf8');

let importCounter = 0;

async function playground() {
  class Element {
    constructor(tag = 'button') {
      this.tag = tag;
      this.value = '';
      this.textContent = '';
      this.innerHTML = '';
      this.selectionStart = 0;
      this.selectionEnd = 0;
      this.listeners = new Map();
      this.attrs = new Map();
      this.classList = { toggle() {} };
    }
    addEventListener(type, handler) {
      if (!this.listeners.has(type)) this.listeners.set(type, []);
      this.listeners.get(type).push(handler);
    }
    setAttribute(k, v) { this.attrs.set(k, String(v)); }
    getAttribute(k) { return this.attrs.get(k) ?? null; }
    removeAttribute(k) { this.attrs.delete(k); }
    matches() { return false; }
    focus() {}
    setSelectionRange(start, end) { this.selectionStart = start; this.selectionEnd = end; }
    dispatch(type, fields = {}) {
      const event = {
        key: '', inputType: '', data: null, timeStamp: 1000, keyCode: 0, isComposing: false,
        ...fields, defaultPrevented: false, preventDefault() { this.defaultPrevented = true; },
      };
      for (const fn of this.listeners.get(type) ?? []) fn(event);
      return event;
    }
  }
  const ids = ['playground-input', 'toggle-lang', 'toggle-tone', 'clear-playground', 'site-lang-toggle', 'download-dmg', 'release-pill'];
  const elements = Object.fromEntries(ids.map((id) => [id, new Element()]));
  const presets = [];
  for (const match of html.matchAll(/class="preset-btn"[^>]*data-keys="([^"]*)"/g)) {
    const btn = new Element('button');
    btn.attrs.set('data-keys', match[1].replace(/&amp;/g, '&'));
    presets.push(btn);
  }
  globalThis.document = {
    documentElement: { lang: 'vi' },
    activeElement: null,
    body: { append() {} },
    createElement: (tag) => new Element(tag),
    getElementById: (id) => elements[id] ?? null,
    addEventListener() {},
    querySelectorAll: (sel) => (sel === '.preset-btn[data-keys]' ? presets : []),
  };
  globalThis.window = {};
  globalThis.requestAnimationFrame = (cb) => cb();
  globalThis.fetch = async () => ({ ok: false });
  const appUrl = `${pathToFileURL(path.join(root, 'site/app.js')).href}?case=${importCounter++}`;
  await import(appUrl);

  const input = elements['playground-input'];
  function typeKeys(keys) {
    for (const ch of Array.from(keys)) {
      input.dispatch('keydown', { key: ch === '⌫' ? 'Backspace' : ch === '\n' ? 'Enter' : ch });
    }
    return input.value;
  }
  return { input, elements, presets, typeKeys };
}

for (const vector of vectors) {
  test(`Swift parity: ${vector.name}`, async () => {
    const p = await playground();
    if (!vector.modernTone) p.elements['toggle-tone'].dispatch('click');
    assert.equal(p.typeKeys(vector.keys), vector.expected);
  });
}

test('all HTML preset buttons produce Swift engine output', async () => {
  const expectedPresets = [
    'việt việt reset server userName github.com ',
    'Hoà bình khoẻ mạnh ',
    'Tôi code Swift trên macOS và iPadOS ',
  ];
  for (let i = 0; i < expectedPresets.length; i += 1) {
    const p = await playground();
    assert.ok(p.presets[i], `preset ${i} exists`);
    p.presets[i].dispatch('click');
    assert.equal(p.input.value, expectedPresets[i]);
  }
});

test('Escape restores only the active word, never previous committed text', async () => {
  const p = await playground();
  p.typeKeys('vieetj nam vieet');
  p.input.dispatch('keydown', { key: 'Escape' });
  assert.equal(p.input.value, 'việt nam vieet');
  p.typeKeys('j ');
  assert.equal(p.input.value, 'việt nam vieetj ');
});

test('Escape without active composition remains available to the page', async () => {
  const p = await playground();
  p.typeKeys('vieetj ');
  assert.equal(p.input.dispatch('keydown', { key: 'Escape' }).defaultPrevented, false);
});

test('native IME and Safari process-key confirmation are never intercepted', async () => {
  const p = await playground();
  assert.equal(p.input.dispatch('keydown', { key: 'e', isComposing: true }).defaultPrevented, false);
  assert.equal(p.input.dispatch('keydown', { key: 'Enter', keyCode: 229 }).defaultPrevented, false);
  assert.equal(p.input.value, '');
});

test('typing at a moved caret preserves both surrounding text and the caret', async () => {
  const p = await playground();
  p.input.value = 'abc def';
  p.input.setSelectionRange(7, 7);
  p.input.dispatch('input');
  p.input.setSelectionRange(4, 4);
  p.typeKeys('vieetj ');
  assert.equal(p.input.value, 'abc việt def');
  assert.equal(p.input.selectionStart, 'abc việt '.length);
});

test('selection replacement does not rewrite the rest of the document', async () => {
  const p = await playground();
  p.input.value = 'abc def';
  p.input.setSelectionRange(0, 0);
  p.input.dispatch('input');
  p.input.setSelectionRange(0, 3);
  p.typeKeys('vieetj');
  assert.equal(p.input.value, 'việt def');
});
