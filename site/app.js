import { InputSession, VitekEngine, defaultOptions } from './engine.mjs';

// Client-side copy command & interactive Vietnamese Telex/VNI playground for viTek GitHub Pages.
// The playground runs the ES-module port of VitekEngine/InputSession (site/engine.mjs), verified
// against ground-truth vectors produced by the Swift engine in CI.

const doc = typeof document !== 'undefined' ? document : null;

// --- Copy button (Invoker Commands + progressive fallback + VoiceOver repeat guard) ---
const copyTimers = new WeakMap();
let lastAnnouncement = '';

function legacyCopy(text) {
  if (!doc) return false;
  const previousFocus = doc.activeElement;
  const field = Object.assign(doc.createElement('textarea'), { value: text });
  field.setAttribute('readonly', '');
  field.style.cssText = 'position:fixed;inset-block-start:0;opacity:0';
  doc.body.append(field);
  field.select();
  try {
    return doc.execCommand('copy');
  } finally {
    field.remove();
    previousFocus?.focus?.({ preventScroll: true });
  }
}

function reportCopy(button, ok) {
  const tip = button.nextElementSibling;
  if (!tip) return;
  clearTimeout(copyTimers.get(button));
  button.removeAttribute('data-copied');
  button.removeAttribute('data-failed');
  let message = ok ? 'Đã sao chép' : 'Không sao chép được';
  if (message === lastAnnouncement) message += ' ';
  lastAnnouncement = message;
  tip.textContent = '';
  void button.offsetWidth;
  button.setAttribute(ok ? 'data-copied' : 'data-failed', '');
  requestAnimationFrame(() => {
    tip.textContent = message;
  });
  copyTimers.set(button, setTimeout(() => {
    button.removeAttribute('data-copied');
    button.removeAttribute('data-failed');
    tip.textContent = '';
  }, 2000));
}

async function copyFromTarget(button, target) {
  if (!button || !target) return;
  const text = target.matches('input, textarea') ? target.value : target.innerText.trim();
  if (!text) return;
  try {
    await navigator.clipboard.writeText(text);
    reportCopy(button, true);
  } catch {
    reportCopy(button, legacyCopy(text));
  }
}

if (doc) {
  doc.addEventListener('command', (event) => {
    if (event.command === '--copy') {
      copyFromTarget(event.source, event.target);
    }
  }, true);

  if (typeof window !== 'undefined' && !('CommandEvent' in window)) {
    doc.addEventListener('click', (event) => {
      if (event.defaultPrevented) return;
      const button = event.target.closest('button[command^="--copy"]');
      if (!button) return;
      const target = doc.getElementById(button.getAttribute('commandfor'));
      if (target) copyFromTarget(button, target);
    });
  }
}

// --- Fetch latest GitHub release for download CTA ---
let latestReleaseTag = null;
const downloadLink = doc?.getElementById('download-dmg');
const releasePill = doc?.getElementById('release-pill');
if (typeof fetch === 'function') {
  fetch('https://api.github.com/repos/luongbinhf/viTek/releases/latest', {
    headers: { Accept: 'application/vnd.github+json' },
  })
    .then((res) => (res.ok ? res.json() : null))
    .then((data) => {
      if (!data || !data.tag_name) return;
      latestReleaseTag = data.tag_name;
      if (releasePill) releasePill.textContent = `Phiên bản ${data.tag_name}`;
      const dmg = Array.isArray(data.assets) ? data.assets.find((a) => a.name && a.name.endsWith('.dmg')) : null;
      if (downloadLink && dmg?.browser_download_url) {
        downloadLink.href = dmg.browser_download_url;
        downloadLink.textContent = pageLang === 'vi' ? `Tải viTek ${data.tag_name} (.DMG)` : `Download viTek ${data.tag_name} (.DMG)`;
      }
    })
    .catch(() => {});
}

// --- Interactive Telex & VNI playground backed by InputSession port ---
const inputEl = doc?.getElementById('playground-input');
const toggleLangBtn = doc?.getElementById('toggle-lang');
const toggleToneBtn = doc?.getElementById('toggle-tone');
const clearBtn = doc?.getElementById('clear-playground');

let vietnameseEnabled = true;
let modernTone = true;
let session = createSession();
// Marked span inside `inputEl.value`: `[markStart, markStart + markLength)`.
let markStart = 0;
let markLength = 0;

function createSession() {
  return new InputSession({
    engine: new VitekEngine(defaultOptions({
      automaticallyDetectsMethod: true,
      toneStyle: modernTone ? 'modern' : 'traditional',
    })),
  });
}

function readValue() { return inputEl ? inputEl.value : ''; }

function caretOffset(value) {
  if (!inputEl) return value.length;
  return inputEl.selectionStart ?? value.length;
}

function setCaret(value, position) {
  inputEl.value = value;
  if (typeof inputEl.setSelectionRange === 'function') {
    inputEl.setSelectionRange(position, position);
  } else {
    inputEl.selectionStart = position;
    inputEl.selectionEnd = position;
  }
}

function insertAtCaret(text) {
  const value = readValue();
  const start = inputEl?.selectionStart ?? value.length;
  const end = inputEl?.selectionEnd ?? start;
  const next = value.slice(0, start) + text + value.slice(end);
  setCaret(next, start + text.length);
  markStart = start + text.length;
  markLength = 0;
}

function applySessionOutput(out) {
  let value = readValue();
  let caret = markStart + markLength;
  for (const cmd of out.commands) {
    if (cmd.type === 'mark') {
      value = value.slice(0, markStart) + cmd.text + value.slice(markStart + markLength);
      markLength = cmd.text.length;
      caret = markStart + markLength;
    } else if (cmd.type === 'insert') {
      value = value.slice(0, markStart) + cmd.text + value.slice(markStart + markLength);
      markLength = 0;
      markStart += cmd.text.length;
      caret = markStart;
    }
  }
  setCaret(value, caret);
}

function commitVisible() {
  const out = session.handle({ type: 'boundary' });
  applySessionOutput(out);
  markLength = 0;
  markStart = (inputEl?.selectionStart ?? 0);
}

function handleBackspace() {
  const value = readValue();
  const selStart = inputEl?.selectionStart ?? value.length;
  const selEnd = inputEl?.selectionEnd ?? selStart;
  if (selStart !== selEnd) {
    // Selected text replacement is committed via standard browser deletion.
    commitVisible();
    const v2 = readValue();
    const next = v2.slice(0, selStart) + v2.slice(selEnd);
    setCaret(next, selStart);
    markStart = selStart;
    markLength = 0;
    return;
  }
  const out = session.handle({ type: 'backspace' });
  applySessionOutput(out);
  if (out.passThrough) {
    const v = readValue();
    const pos = inputEl?.selectionStart ?? v.length;
    if (pos > 0) {
      // Remove the preceding Unicode code point without splitting surrogate pairs.
      const chars = Array.from(v.slice(0, pos));
      const removedLen = chars[chars.length - 1].length;
      const next = v.slice(0, pos - removedLen) + v.slice(pos);
      setCaret(next, pos - removedLen);
      markStart = pos - removedLen;
    }
  }
}

function handleEscape() {
  if (session.engine.isComposing) {
    const commands = session.restoreRawKeys();
    applySessionOutput({ commands, passThrough: false });
    session.discard();
    markLength = 0;
    markStart = inputEl?.selectionStart ?? markStart;
    return true;
  }
  return false;
}

function typeCharacter(ch) {
  if (!vietnameseEnabled) {
    commitVisible();
    insertAtCaret(ch);
    return;
  }
  const value = readValue();
  const selStart = inputEl?.selectionStart ?? value.length;
  const selEnd = inputEl?.selectionEnd ?? selStart;
  const expectedCaret = markStart + markLength;
  if (session.engine.isComposing && (selStart !== expectedCaret || selEnd !== expectedCaret)) {
    // Caret moved (mouse click / arrow / selection) away from the live composition: keep visible text
    // as committed and start fresh at the new caret position.
    session.discard();
    markLength = 0;
    markStart = selStart;
  } else if (selStart !== selEnd) {
    session.discard();
    markLength = 0;
    const next = value.slice(0, selStart) + value.slice(selEnd);
    setCaret(next, selStart);
    markStart = selStart;
  } else if (markLength === 0 && !session.engine.isComposing) {
    markStart = selStart;
  }
  const out = session.handle({ type: 'character', value: ch });
  applySessionOutput(out);
  if (out.passThrough) insertAtCaret(ch);
}

if (inputEl) {
  inputEl.addEventListener('keydown', (event) => {
    // Never hijack native IME composition or Safari's process-key confirmation events.
    if (event.isComposing || event.keyCode === 229) return;
    if (event.metaKey || event.ctrlKey || event.altKey) {
      commitVisible();
      return;
    }
    if (event.key === 'Escape') {
      if (handleEscape()) event.preventDefault();
      return;
    }
    if (event.key === 'Backspace') {
      event.preventDefault();
      handleBackspace();
      return;
    }
    if (event.key === 'Enter') {
      event.preventDefault();
      commitVisible();
      insertAtCaret('\n');
      return;
    }
    if (event.key && event.key.length === 1) {
      event.preventDefault();
      typeCharacter(event.key);
    }
  });

  inputEl.addEventListener('input', () => {
    // External paste / native IME commit: resync shadow state with the actual textarea value.
    session.discard();
    markLength = 0;
    markStart = caretOffset(inputEl.value);
  });
}

// --- Bilingual VI <-> EN switch for GitHub Pages UI ---
const translations = {
  vi: {
    skip: 'Bỏ qua điều hướng, tới nội dung chính',
    navAdvantages: 'Ưu điểm',
    navFeatures: 'Tính năng',
    navInstall: 'Cài đặt',
    perfPill: 'p99 ~4 µs CPU · Apple Silicon',
    heroTitle: 'Bộ gõ tiếng Việt <span class="gradient-text">100% Swift Native</span> cho hệ sinh thái Apple',
    heroLead: 'Lõi Swift 6 dùng chung cho <strong>macOS 14+</strong> và <strong>iOS / iPadOS 26+</strong>. Tự nhận Telex &amp; VNI theo từng từ, không cần quyền Trợ năng để gõ, không thu thập dữ liệu.',
    ctaDownload: 'Tải viTek cho macOS (.DMG)',
    ctaGithub: 'Xem mã nguồn trên GitHub',
    playHeading: 'Gõ thử Telex & VNI trực tiếp',
    playHint: 'Thử gõ Telex, VNI và từ tiếng Anh / code trong cùng một câu.',
    presetMix: 'Mẫu chuẩn',
    presetTone: 'Dấu mới/cũ',
    presetCode: 'Pha Việt–Anh',
    presetClear: 'Xoá',
    playNote: 'Nhấn <kbd>Esc</kbd> khi đang gõ một từ để hoàn tác ngay về phím gốc.',
    advTitle: 'Vì sao chọn viTek? — 6 Ưu điểm cốt lõi',
    adv1Title: '100% Swift 6 Native',
    adv1Desc: 'Một lõi thuần Swift dùng chung cho macOS, iOS và iPadOS; kiểm tra strict concurrency 0 cảnh báo.',
    adv2Title: 'Không cần Trợ năng để gõ',
    adv2Desc: 'Gõ tiếng Việt qua IMK chuẩn, không đọc phím chữ bằng CGEventTap (chỉ đếm flagsChanged khi có quyền Trợ năng) và không thu thập dữ liệu trên iOS.',
    adv3Title: 'Bảo vệ Tiếng Anh & Code',
    adv3Desc: 'Khử mơ hồ ngữ cảnh (been, soon, noon, lose) và Smart Bypass cho camelCase, snake_case, URL.',
    adv4Title: 'Ổn định trên Web & Electron',
    adv4Desc: 'DocumentSession xác minh vùng sửa trước khi chèn, không gửi Backspace giả trên Chrome và VS Code.',
    adv5Title: 'Tốc độ dưới micro-giây',
    adv5Desc: 'Lõi tra vần nhanh: gõ phím p50 ~1 µs, p99 < 12 µs CPU trên Apple Silicon (đo bằng vitek-bench).',
    adv6Title: 'MIT Mở & Dữ liệu sạch',
    adv6Desc: 'Nguồn gốc sạch, không sao chép từ bộ gõ khác, cập nhật kiểm tra SHA-256 bắt buộc.',
    featTitle: '4 Nhóm Tính năng Chuẩn hoá',
    feat1Title: '1. Bộ gõ Song ngữ & ANE Thông minh',
    feat1Desc: 'Tự nhận Telex & VNI từng từ, đổi mượt uô ↔ ươ, gõ nhanh viw/yw/uyw, mô hình ANE Core ML nhận diện ngữ cảnh câu song ngữ ngoài luồng phím nóng và HUD Liquid Glass VI ↔ EN.',
    feat2Title: '2. Gõ tắt Thông minh, Ngữ nghĩa & Clipboard',
    feat2Desc: 'Tự động gợi ý tạo gõ tắt từ cụm hay gõ, tiên đoán Trigram + SemanticRanker (⌥ Space / ⌥ 1–5), Clipboard Liquid Glass (⌃⌥V macOS / 📋 iOS) & đồng bộ iCloud tuỳ chọn.',
    feat3Title: '3. Tác vụ Nhanh ⌃⌥A & Apple Intelligence',
    feat3Desc: 'Bảng nổi ⌃⌥A tại con trỏ thay văn bản đang chọn bằng các chế độ Apple Intelligence trên thiết bị cùng công cụ chuyển mã offline Unicode NFC.',
    feat4Title: '4. Bàn phím iOS, iPadOS & Màn hình Gập (Duo)',
    feat4Desc: 'Tự nhận diện tư thế KeyboardPosture: gõ một tay, Split Keyboard và Cầu nối trung tâm, gõ lướt Glide, vuốt xuống gõ số/ký hiệu & Magic Keyboard.',
    benchTitle: 'Hiệu năng lõi trên Apple Silicon (CPU thread time)',
    benchCore: 'Lõi gõ phím viTek (p99 CPU)',
    benchPred: 'Tra gợi ý từ cục bộ (không gồm Emoji/host)',
    benchFrame: 'Ngân sách 1 khung hình 120Hz (8.330 µs)',
    dmgTitle: 'Cài đặt macOS trực quan & Bắt đầu nhanh',
    dmgDesc: 'Khung cài đặt <code>.DMG</code> thiết kế trực quan: kéo <strong>Cài viTek</strong> vào <strong>Applications</strong>, mở lên để cài nguyên tử vào <code>~/Library/Input Methods</code> và bật nguồn nhập.',
    linkMac: 'Hướng dẫn macOS (DMG & Homebrew) →',
    linkIOS: 'Hướng dẫn iOS / iPadOS & TestFlight →',
    dmgCaption: 'Khung kéo thả DMG Retina đi kèm linh vật Cú Lạc viTek.',
    footerLicense: '<strong>viTek</strong> — Phát hành mã nguồn mở theo <a href="https://github.com/luongbinhf/viTek/blob/main/LICENSE">Giấy phép MIT</a>.',
    footerSec: 'Bảo mật',
    footerContrib: 'Đóng góp',
  },
  en: {
    skip: 'Skip navigation, go to main content',
    navAdvantages: 'Advantages',
    navFeatures: 'Features',
    navInstall: 'Install',
    perfPill: 'p99 ~4 µs CPU · Apple Silicon',
    heroTitle: '100% <span class="gradient-text">Swift Native</span> Vietnamese Input Method for Apple',
    heroLead: 'Shared pure Swift 6 core for <strong>macOS 14+</strong> and <strong>iOS / iPadOS 26+</strong>. Automatic per-word Telex &amp; VNI detection, zero Accessibility required to type, zero telemetry.',
    ctaDownload: 'Download viTek for macOS (.DMG)',
    ctaGithub: 'View Source on GitHub',
    playHeading: 'Live Telex & VNI Playground',
    playHint: 'Mix Telex, VNI, and English/code tokens freely inside a single sentence.',
    presetMix: 'Mix Sample',
    presetTone: 'Tone Style',
    presetCode: 'Mixed Code',
    presetClear: 'Clear',
    playNote: 'Press <kbd>Esc</kbd> mid-word to immediately revert to the raw typed keys.',
    advTitle: 'Why viTek? — 6 Core Advantages',
    adv1Title: '100% Swift 6 Native',
    adv1Desc: 'One shared pure-Swift core across macOS, iOS, and iPadOS under strict concurrency with zero warnings.',
    adv2Title: 'No Accessibility Required',
    adv2Desc: 'Standard IMK typing without keylogging CGEventTap (counts flagsChanged only if Accessibility is already granted); offline on iOS.',
    adv3Title: 'English & Code Protection',
    adv3Desc: 'Context disambiguation (been, soon, noon, lose) and Smart Token Bypass for camelCase, snake_case, and URLs.',
    adv4Title: 'Rock-Solid on Web & Electron',
    adv4Desc: 'DocumentSession verifies UTF-16 ranges before editing — no synthetic Backspace hacks in Chrome or VS Code.',
    adv5Title: 'Sub-Microsecond Speed',
    adv5Desc: 'Fast rime lookup: ~1 µs keystroke p50 and <12 µs CPU p99 on Apple Silicon (vitek-bench).',
    adv6Title: 'MIT Open Source & SHA-256',
    adv6Desc: 'Clean-room provenance with zero copied IME code, plus SHA-256 verified updates.',
    featTitle: '4 Standardized Feature Groups',
    feat1Title: '1. Smart Bilingual & ANE Engine',
    feat1Desc: 'Per-word Telex & VNI detection, smooth uô ↔ ươ switching, viw/yw/uyw Quick Telex, ANE Core ML sentence context disambiguation, and VI ↔ EN HUD.',
    feat2Title: '2. Smart Macros, Semantic Ranking & Clipboard',
    feat2Desc: 'Collision-free shortcut mining from repeated phrases, Trigram + SemanticRanker prediction (⌥ Space / ⌥ 1–5), Liquid Glass Clipboard, and opt-in iCloud sync.',
    feat3Title: '3. Cursor Quick Actions (⌃⌥A) & Apple Intelligence',
    feat3Desc: 'Floating ⌃⌥A palette with on-device Apple Intelligence modes and Unicode NFC tools.',
    feat4Title: '4. Adaptive iOS, iPadOS & Foldable (Duo) Keyboard',
    feat4Desc: 'Posture-aware layout: One-Handed mode, Split Keyboard, Center Bridge, Vietnamese Glide typing, flick-down symbols, and Magic Keyboard support.',
    benchTitle: 'Core Engine Performance on Apple Silicon (CPU thread time)',
    benchCore: 'viTek Core Engine (CPU p99)',
    benchPred: 'Local Word Lookup (excludes Emoji/host)',
    benchFrame: '120Hz ProMotion Frame Budget (8,330 µs)',
    dmgTitle: 'Visual macOS Installer & Quick Start',
    dmgDesc: 'Intuitive <code>.DMG</code>: drag <strong>Cài viTek</strong> into <strong>Applications</strong> and launch once to atomically install into <code>~/Library/Input Methods</code>.',
    linkMac: 'macOS Guide (DMG & Homebrew) →',
    linkIOS: 'iOS / iPadOS & TestFlight Guide →',
    dmgCaption: 'Retina drag-and-drop DMG installer featuring the viTek Lac Owl mascot.',
    footerLicense: '<strong>viTek</strong> — Open source under the <a href="https://github.com/luongbinhf/viTek/blob/main/LICENSE">MIT License</a>.',
    footerSec: 'Security',
    footerContrib: 'Contributing',
  },
};

let pageLang = 'vi';
const siteLangBtn = doc?.getElementById('site-lang-toggle');
siteLangBtn?.addEventListener('click', () => {
  pageLang = pageLang === 'vi' ? 'en' : 'vi';
  doc.documentElement.lang = pageLang;
  siteLangBtn.textContent = pageLang === 'vi' ? 'EN' : 'VI';
  const dict = translations[pageLang];
  doc.querySelectorAll('[data-i18n]').forEach((el) => {
    const key = el.getAttribute('data-i18n');
    if (key && dict[key]) el.innerHTML = dict[key];
  });
  if (downloadLink && latestReleaseTag) {
    downloadLink.textContent = pageLang === 'vi' ? `Tải viTek ${latestReleaseTag} (.DMG)` : `Download viTek ${latestReleaseTag} (.DMG)`;
  }
});

toggleLangBtn?.addEventListener('click', () => {
  commitVisible();
  vietnameseEnabled = !vietnameseEnabled;
  session = createSession();
  toggleLangBtn.textContent = vietnameseEnabled ? 'VI' : 'EN';
  toggleLangBtn.classList.toggle('chip-active', vietnameseEnabled);
  toggleLangBtn.setAttribute('aria-pressed', String(vietnameseEnabled));
});

toggleToneBtn?.addEventListener('click', () => {
  commitVisible();
  modernTone = !modernTone;
  session = createSession();
  toggleToneBtn.textContent = modernTone ? 'Dấu mới: hoà' : 'Dấu cũ: hòa';
  toggleToneBtn.setAttribute('aria-pressed', String(modernTone));
});

doc?.querySelectorAll('.preset-btn[data-keys]').forEach((btn) => {
  btn.addEventListener('click', () => {
    session = createSession();
    if (!inputEl) return;
    inputEl.value = '';
    markStart = 0;
    markLength = 0;
    setCaret('', 0);
    const keys = btn.getAttribute('data-keys') || '';
    for (const ch of Array.from(keys)) typeCharacter(ch);
    inputEl.focus?.();
  });
});

clearBtn?.addEventListener('click', () => {
  session = createSession();
  if (inputEl) {
    inputEl.value = '';
    markStart = 0;
    markLength = 0;
    setCaret('', 0);
    inputEl.focus?.();
  }
});
