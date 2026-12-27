// ES module port of viTek's VitekEngine + InputSession (zero dependencies) for the web playground.
// Phonology inventories and English/habit lists come from site/engine-data.mjs, generated directly
// from Sources/VitekEngine by scripts/generate_site_data.py so the browser matches Swift tables.

import { engineData } from './engine-data.mjs';

export const Mark = Object.freeze({ none: 0, circumflex: 1, breve: 2, horn: 3, stroke: 4 });
export const Tone = Object.freeze({ level: 0, grave: 1, acute: 2, hook: 3, tilde: 4, dot: 5 });

const VOWEL_BASES = new Set(['a', 'e', 'i', 'o', 'u', 'y']);
const isAsciiLetter = (b) => b !== undefined && ((b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A));
const byteOf = (ch) => (ch && ch.codePointAt(0) <= 0x7F ? ch.codePointAt(0) : -1);
const lowerByte = (b) => (b >= 0x41 && b <= 0x5A ? b | 0x20 : b);

function Form(base, mark = Mark.none) { return { base, mark }; }
function formEq(a, b) { return a.base === b.base && a.mark === b.mark; }
function formKey(f) { return `${f.base}:${f.mark}`; }
function formsKey(arr) { return arr.map(formKey).join(','); }
function isVowel(f) { return VOWEL_BASES.has(f.base); }
function hasVowelMark(f) { return isVowel(f) && f.mark !== Mark.none; }

function formAccepts(f, mark) {
  if (mark === Mark.none) return true;
  switch (f.base) {
    case 'a': return mark === Mark.circumflex || mark === Mark.breve;
    case 'e': return mark === Mark.circumflex;
    case 'o': return mark === Mark.circumflex || mark === Mark.horn;
    case 'u': return mark === Mark.horn;
    case 'd': return mark === Mark.stroke;
    default: return false;
  }
}

const GLYPH_ROWS = [
  [Form('a'), 'aàáảãạ', 'AÀÁẢÃẠ'],
  [Form('a', Mark.breve), 'ăằắẳẵặ', 'ĂẰẮẲẴẶ'],
  [Form('a', Mark.circumflex), 'âầấẩẫậ', 'ÂẦẤẨẪẬ'],
  [Form('e'), 'eèéẻẽẹ', 'EÈÉẺẼẸ'],
  [Form('e', Mark.circumflex), 'êềếểễệ', 'ÊỀẾỂỄỆ'],
  [Form('i'), 'iìíỉĩị', 'IÌÍỈĨỊ'],
  [Form('o'), 'oòóỏõọ', 'OÒÓỎÕỌ'],
  [Form('o', Mark.circumflex), 'ôồốổỗộ', 'ÔỒỐỔỖỘ'],
  [Form('o', Mark.horn), 'ơờớởỡợ', 'ƠỜỚỞỠỢ'],
  [Form('u'), 'uùúủũụ', 'UÙÚỦŨỤ'],
  [Form('u', Mark.horn), 'ưừứửữự', 'ƯỪỨỬỮỰ'],
  [Form('y'), 'yỳýỷỹỵ', 'YỲÝỶỸỴ'],
];

const glyphByForm = new Map(GLYPH_ROWS.map(([f, lo, up]) => [formKey(f), { lower: Array.from(lo), upper: Array.from(up) }]));
const glyphParsed = new Map();
for (const [f, lo, up] of GLYPH_ROWS) {
  for (let t = 0; t < 6; t += 1) {
    glyphParsed.set(lo[t], { form: { ...f }, tone: t, upper: false });
    glyphParsed.set(up[t], { form: { ...f }, tone: t, upper: true });
  }
}
glyphParsed.set('đ', { form: Form('d', Mark.stroke), tone: Tone.level, upper: false });
glyphParsed.set('Đ', { form: Form('d', Mark.stroke), tone: Tone.level, upper: true });

function glyphChar(form, upper, tone) {
  if (formEq(form, Form('d', Mark.stroke))) return upper ? 'Đ' : 'đ';
  const row = glyphByForm.get(formKey(form));
  if (row) return (upper ? row.upper : row.lower)[tone];
  return String.fromCharCode(upper ? form.base.charCodeAt(0) - 32 : form.base.charCodeAt(0));
}

function parseGlyph(ch) {
  if (ch.length !== 1) return null;
  const b = byteOf(ch);
  if (isAsciiLetter(b)) return { form: Form(String.fromCharCode(lowerByte(b))), tone: Tone.level, upper: b >= 0x41 && b <= 0x5A };
  const hit = glyphParsed.get(ch);
  return hit ? { form: { ...hit.form }, tone: hit.tone, upper: hit.upper } : null;
}

function forms(spelling) {
  return Array.from(spelling).map((ch) => {
    const p = parseGlyph(ch);
    return p ? { ...p.form, mark: ch === 'đ' || ch === 'Đ' ? Mark.stroke : p.form.mark } : null;
  }).filter(Boolean);
}

const F_Q = Form('q'), F_U = Form('u'), F_G = Form('g'), F_I = Form('i'), F_Y = Form('y');
const F_A = Form('a'), F_E = Form('e'), F_O = Form('o');
const F_ABREVE = Form('a', Mark.breve), F_ECIRC = Form('e', Mark.circumflex), F_ICIRC = Form('i', Mark.circumflex);

const onsets = engineData.onsets.map(forms);
const onsetsSet = new Set(onsets.map(formsKey));
const onsetPrefixes = new Set([formsKey([])]);
for (const onset of onsets) {
  for (let len = 1; len <= onset.length; len += 1) onsetPrefixes.add(formsKey(onset.slice(0, len)));
}

function startsWithForms(arr, prefix) {
  if (arr.length < prefix.length) return false;
  for (let i = 0; i < prefix.length; i += 1) if (!formEq(arr[i], prefix[i])) return false;
  return true;
}

const rhymesAll = engineData.rhymes.map(forms);
const rhymesAfterNothing = rhymesAll.filter((r) => !startsWithForms(r, [F_I, F_ECIRC]));
const rhymesAfterConsonant = rhymesAll.filter((r) => !startsWithForms(r, [F_Y, F_ECIRC]));

const rhymesAfterQu = (() => {
  const map = new Map([['au', forms('au')]]);
  for (const rhyme of rhymesAll) {
    if (rhyme.length < 2) continue;
    const rest = rhyme.slice(1);
    if (formEq(rhyme[0], F_O) && [F_A, F_ABREVE, F_E].some((t) => formEq(rhyme[1], t))) map.set(formsKey(rest), rest);
    if (formEq(rhyme[0], F_U) && isVowel(rhyme[1])) map.set(formsKey(rest), rest);
    if (formEq(rhyme[0], F_U) && formEq(rhyme[1], F_Y)
        && !rhyme.some((f) => f.base === 'e' || f.base === 'a')) {
      const r = [Form('i'), ...rhyme.slice(2)];
      map.set(formsKey(r), r);
    }
  }
  return Array.from(map.values());
})();

const rhymesAfterGi = (() => {
  const map = new Map();
  for (const rhyme of rhymesAll) {
    if (startsWithForms(rhyme, [F_I, F_ECIRC])) {
      const r = rhyme.slice(1);
      map.set(formsKey(r), r);
    } else if (rhyme[0].base !== 'i' && rhyme[0].base !== 'y') {
      map.set(formsKey(rhyme), rhyme);
    }
  }
  return Array.from(map.values());
})();

function makeRhymeIndex(list) {
  const complete = new Set(list.map(formsKey));
  const byFirstBase = new Map();
  for (const r of list) {
    if (!r.length) continue;
    if (!byFirstBase.has(r[0].base)) byFirstBase.set(r[0].base, []);
    byFirstBase.get(r[0].base).push(r);
  }
  return { complete, byFirstBase };
}

const indexAfterNothing = makeRhymeIndex(rhymesAfterNothing);
const indexAfterConsonant = makeRhymeIndex(rhymesAfterConsonant);
const indexAfterQu = makeRhymeIndex(rhymesAfterQu);
const indexAfterGi = makeRhymeIndex(rhymesAfterGi);

function rhymeIndex(onsetSlice) {
  if (onsetSlice.length === 0) return indexAfterNothing;
  if (onsetSlice.length === 2) {
    if (formEq(onsetSlice[0], Form('q')) && formEq(onsetSlice[1], F_U)) return indexAfterQu;
    if (formEq(onsetSlice[0], F_G) && formEq(onsetSlice[1], F_I)) return indexAfterGi;
  }
  return indexAfterConsonant;
}

function segments(formsArr) {
  let index = 0;
  while (index < formsArr.length && !isVowel(formsArr[index])) index += 1;
  let onsetEnd = index;
  if (index === 1 && formsArr.length >= 2 && formEq(formsArr[0], F_Q) && formEq(formsArr[1], F_U)) {
    onsetEnd = 2;
  } else if (index === 1 && formsArr.length >= 3 && formEq(formsArr[0], F_G) && formEq(formsArr[1], F_I) && isVowel(formsArr[2])) {
    onsetEnd = 2;
  }
  let vowelEnd = onsetEnd;
  while (vowelEnd < formsArr.length && isVowel(formsArr[vowelEnd])) vowelEnd += 1;
  let end = vowelEnd;
  while (end < formsArr.length && !isVowel(formsArr[end])) end += 1;
  return { onsetEnd, vowelEnd, hasVowel: vowelEnd > onsetEnd, isSingleSyllable: end === formsArr.length };
}

function isStop(f) { return formEq(f, Form('c')) || formEq(f, Form('p')) || formEq(f, Form('t')); }

function spellingAllows(onsetSlice, rhymeStart) {
  const front = rhymeStart.base === 'e' || rhymeStart.base === 'i' || rhymeStart.base === 'y';
  switch (onsetSlice.length) {
    case 1: {
      const o = onsetSlice[0];
      if (formEq(o, Form('k'))) return front;
      if (formEq(o, Form('c'))) return !front;
      if (formEq(o, F_G)) return !front || formEq(rhymeStart, F_I);
      return true;
    }
    case 2: {
      const a = onsetSlice[0], b = onsetSlice[1];
      if (formEq(a, F_G) && formEq(b, Form('h'))) return front;
      if (formEq(a, Form('n')) && formEq(b, Form('g'))) return !front;
      return true;
    }
    case 3: {
      if (formEq(onsetSlice[0], Form('n')) && formEq(onsetSlice[1], Form('g')) && formEq(onsetSlice[2], Form('h'))) return front;
      return true;
    }
    default: return true;
  }
}

export function isPlausiblePrefix(formsArr, tone) {
  const parts = segments(formsArr);
  if (!parts.isSingleSyllable) return false;
  if (!parts.hasVowel) return tone === Tone.level && onsetPrefixes.has(formsKey(formsArr));
  const onsetSlice = formsArr.slice(0, parts.onsetEnd);
  if (onsetSlice.length > 0 && !onsetsSet.has(formsKey(onsetSlice))) return false;
  const rhyme = formsArr.slice(parts.onsetEnd);
  const firstForm = rhyme[0];
  if (!spellingAllows(onsetSlice, firstForm)) return false;
  if (parts.vowelEnd < formsArr.length && isStop(formsArr[parts.vowelEnd]) && ![Tone.level, Tone.acute, Tone.dot].includes(tone)) {
    return false;
  }
  const bucket = rhymeIndex(onsetSlice).byFirstBase.get(firstForm.base);
  if (!bucket) return false;
  return bucket.some((candidate) => {
    if (candidate.length < rhyme.length) return false;
    for (let i = 0; i < rhyme.length; i += 1) {
      const typed = rhyme[i], target = candidate[i];
      if (!formEq(typed, target) && !(typed.mark === Mark.none && typed.base === target.base)) return false;
    }
    return true;
  });
}

export function isCompleteSyllable(formsArr, tone) {
  const parts = segments(formsArr);
  if (!parts.isSingleSyllable || !parts.hasVowel) return false;
  const onsetSlice = formsArr.slice(0, parts.onsetEnd);
  if (onsetSlice.length > 0 && !onsetsSet.has(formsKey(onsetSlice))) return false;
  const rhyme = formsArr.slice(parts.onsetEnd);
  if (!spellingAllows(onsetSlice, rhyme[0])) return false;
  if (parts.vowelEnd < formsArr.length && isStop(formsArr[parts.vowelEnd]) && ![Tone.acute, Tone.dot].includes(tone)) {
    return false;
  }
  return rhymeIndex(onsetSlice).complete.has(formsKey(rhyme));
}

function toneIndex(letters, style) {
  const formsArr = letters.map((l) => l.form);
  const parts = segments(formsArr);
  if (!parts.hasVowel) {
    for (let i = formsArr.length - 1; i >= 0; i -= 1) if (isVowel(formsArr[i])) return i;
    return null;
  }
  const v = [];
  for (let i = parts.onsetEnd; i < parts.vowelEnd; i += 1) v.push(i);
  if (v.length === 1) return v[0];
  for (let k = v.length - 1; k >= 0; k -= 1) {
    if (hasVowelMark(formsArr[v[k]])) return v[k];
  }
  if (parts.vowelEnd < letters.length) return parts.vowelEnd - 1;
  if (v.length >= 3) return parts.onsetEnd + 1;
  const b0 = formsArr[v[0]].base, b1 = formsArr[v[1]].base;
  if ((b0 === 'o' && (b1 === 'a' || b1 === 'e')) || (b0 === 'u' && b1 === 'y')) {
    return style === 'modern' ? v[1] : v[0];
  }
  return v[0];
}

function inputAction(method, byte, options) {
  const ch = String.fromCharCode(lowerByte(byte));
  if (method === 'telex') {
    switch (ch) {
      case 's': return { kind: 'tone', tone: Tone.acute };
      case 'f': return { kind: 'tone', tone: Tone.grave };
      case 'r': return { kind: 'tone', tone: Tone.hook };
      case 'x': return { kind: 'tone', tone: Tone.tilde };
      case 'j': return { kind: 'tone', tone: Tone.dot };
      case 'z': return { kind: 'clearTone' };
      case 'a': case 'e': case 'o': return { kind: 'circumflex', vowel: ch };
      case 'w': return { kind: 'hornOrBreve' };
      case 'd': return { kind: 'stroke' };
      default: break;
    }
    if (options.bracketVowels) {
      const raw = String.fromCharCode(byte);
      if (raw === '[') return { kind: 'insert', form: Form('o', Mark.horn) };
      if (raw === ']') return { kind: 'insert', form: Form('u', Mark.horn) };
      if (raw === '{') return { kind: 'insert', form: Form('o', Mark.horn), upper: true };
      if (raw === '}') return { kind: 'insert', form: Form('u', Mark.horn), upper: true };
    }
    return null;
  }
  switch (String.fromCharCode(byte)) {
    case '1': return { kind: 'tone', tone: Tone.acute };
    case '2': return { kind: 'tone', tone: Tone.grave };
    case '3': return { kind: 'tone', tone: Tone.hook };
    case '4': return { kind: 'tone', tone: Tone.tilde };
    case '5': return { kind: 'tone', tone: Tone.dot };
    case '6': return { kind: 'circumflex', vowel: null };
    case '7': return { kind: 'horn' };
    case '8': return { kind: 'breve' };
    case '9': return { kind: 'stroke' };
    case '0': return { kind: 'clearTone' };
    default: return null;
  }
}

const englishWordsSet = new Set(engineData.englishWords);
const repeatedEnglishSet = new Set(engineData.repeatedEnglish);
const longestRepeatedWord = engineData.repeatedEnglish.reduce((m, w) => Math.max(m, w.length), 0);
const protectedTranspositions = new Set(engineData.protectedTranspositions);
const habitsSets = {
  needsEnglishContext: new Set(engineData.needsEnglishContext),
  vietnameseCues: new Set(engineData.vietnameseCues),
  ambiguous: new Set(engineData.ambiguous),
  codeSwitchAmbiguous: new Set(engineData.codeSwitchAmbiguous),
  englishCues: new Set(engineData.englishCues),
};

function keepsRepeatedToneKey(keysArr) {
  if (keysArr.length > longestRepeatedWord) return false;
  let lower = '';
  for (const ch of keysArr) {
    const b = byteOf(ch);
    if (!isAsciiLetter(b)) return false;
    lower += String.fromCharCode(lowerByte(b));
  }
  return repeatedEnglishSet.has(lower);
}

function englishKeepsKeys(keys, options) {
  if (!options.keepEnglishWords || options.inputMethod !== 'telex') return false;
  const utf8 = new TextEncoder().encode(keys);
  if (!utf8.length) return false;
  const last = utf8[utf8.length - 1];
  if (inputAction(options.inputMethod, last, options) !== null) return false;
  return englishWordsSet.has(keys.toLowerCase());
}

export function defaultOptions(overrides = {}) {
  return {
    inputMethod: 'telex',
    automaticallyDetectsMethod: false,
    toneStyle: 'modern',
    spellCheck: true,
    restoreInvalidWords: true,
    standaloneW: true,
    bracketVowels: false,
    quickStartConsonants: false,
    quickEndConsonants: false,
    keepEnglishWords: true,
    quickTelexW: true,
    smartTypoRecovery: true,
    customEnglishWords: new Set(),
    ...overrides,
  };
}

class Composer {
  constructor(options) {
    this.options = options;
    this.mode = 'vietnamese';
    this.letters = [];
    this.tone = Tone.level;
    this.keys = [];
    this.text = [];
    this.standaloneW = null;
    this.quickWInsertion = null;
    this.quickStartBase = null;
    this.didExplicitUndo = false;
  }

  isEmpty() {
    if (this.mode === 'vietnamese') return this.letters.length === 0;
    if (this.mode === 'literal') return this.text.length === 0;
    return this.keys.length === 0;
  }

  display() {
    if (this.mode === 'vietnamese') return this.render(this.letters, this.tone);
    if (this.mode === 'literal') return this.text.join('');
    return this.keys.join('');
  }

  vowelsRange() {
    return segments(this.letters.map((l) => l.form));
  }

  static isLetterKey(key) {
    if (byteOf(key) >= 0) return isAsciiLetter(byteOf(key));
    return parseGlyph(key) !== null;
  }

  type(key) {
    if (this.mode === 'restored') {
      if (!Composer.isLetterKey(key)) return false;
      this.keys.push(key);
      this.recoverTranspositionIfNeeded();
      return true;
    }
    if (this.mode === 'literal') {
      if (!Composer.isLetterKey(key)) return false;
      this.appendLiteral(key);
      this.recoverTranspositionIfNeeded();
      return true;
    }
    return this.typeVietnamese(key);
  }

  keepLiteral() { this.text = this.keys.slice(); this.mode = 'literal'; }

  keepLiteralAppending(key) { this.keys.push(key); this.keepLiteral(); }

  typeVietnamese(key) {
    const byte = byteOf(key);
    if (byte < 0) {
      const parsed = parseGlyph(key);
      if (!parsed) return false;
      this.append({ form: parsed.form, upper: parsed.upper }, key, parsed.tone);
      return true;
    }
    if (this.options.inputMethod === 'telex') {
      if (this.options.quickStartConsonants && this.applyQuickStartConsonant(byte, key)) return true;
      if (this.options.quickEndConsonants && this.applyQuickEndConsonant(byte, key)) return true;
    }
    const action = inputAction(this.options.inputMethod, byte, this.options);
    if (action && this.apply(action, key)) return true;
    if (!isAsciiLetter(byte)) return false;
    this.append({ form: Form(String.fromCharCode(lowerByte(byte))), upper: byte >= 0x41 && byte <= 0x5A }, key, Tone.level);
    return true;
  }

  applyQuickStartConsonant(byte, key) {
    const lower = String.fromCharCode(lowerByte(byte));
    if (this.quickStartBase !== null && this.letters.length === 2 && this.tone === Tone.level && lower === this.quickStartBase) {
      this.letters.pop();
      this.quickStartBase = null;
      this.undo(key);
      return true;
    }
    if (this.letters.length !== 1 || this.tone !== Tone.level
        || this.letters[0].form.mark !== Mark.none || this.letters[0].form.base !== lower) return false;
    const map = { c: 'h', g: 'i', k: 'h', n: 'g', p: 'h', q: 'u', t: 'h' };
    const secondBase = map[lower];
    if (!secondBase) return false;
    const second = { form: Form(secondBase), upper: byte >= 0x41 && byte <= 0x5A };
    if (!this.accept([...this.letters, second], this.tone, key)) return false;
    this.quickStartBase = lower;
    return true;
  }

  applyQuickEndConsonant(byte, key) {
    const run = this.vowelsRange();
    if (run.vowelEnd === run.onsetEnd || run.vowelEnd !== this.letters.length) return false;
    const map = { g: ['n', 'g'], h: ['n', 'h'], k: ['c', 'h'] };
    const pair = map[String.fromCharCode(lowerByte(byte))];
    if (!pair) return false;
    const upper = byte >= 0x41 && byte <= 0x5A;
    const candidate = [...this.letters,
      { form: Form(pair[0]), upper }, { form: Form(pair[1]), upper }];
    if (!isPlausiblePrefix(candidate.map((l) => l.form), this.tone)) return false;
    this.letters = candidate;
    this.keys.push(key);
    return true;
  }

  apply(action, key) {
    switch (action.kind) {
      case 'tone': return this.applyTone(action.tone, key);
      case 'clearTone':
        if (this.tone === Tone.level) return false;
        this.tone = Tone.level;
        this.keys.push(key);
        return true;
      case 'circumflex': return this.applyCircumflex(action.vowel, key);
      case 'horn': return this.applyHornOrBreve(true, false, key);
      case 'breve': return this.applyHornOrBreve(false, true, key);
      case 'hornOrBreve':
        if (this.options.quickTelexW && this.applyQuickTelexW(key)) return true;
        return this.applyHornOrBreve(true, true, key);
      case 'stroke': return this.applyStroke(key);
      case 'insert':
        return this.accept([...this.letters, { form: action.form, upper: Boolean(action.upper) }], this.tone, key);
      default: return false;
    }
  }

  applyTone(newTone, key) {
    const run = this.vowelsRange();
    if (run.vowelEnd <= run.onsetEnd) return false;
    if (this.tone === newTone) {
      this.tone = Tone.level;
      this.undo(key);
      return true;
    }
    return this.accept(this.letters, newTone, key);
  }

  applyCircumflex(vowel, key) {
    const run = this.vowelsRange();
    const targets = (f) => formAccepts(f, Mark.circumflex) && (vowel === null || f.base === vowel);
    for (let i = run.vowelEnd - 1; i >= run.onsetEnd; i -= 1) {
      if (!targets(this.letters[i].form) || this.letters[i].form.mark === Mark.circumflex) continue;
      const candidate = this.letters.map((l) => ({ form: { ...l.form }, upper: l.upper }));
      candidate[i].form.mark = Mark.circumflex;
      if (candidate[i].form.base === 'o' && i > run.onsetEnd && formEq(candidate[i - 1].form, Form('u', Mark.horn))) {
        candidate[i - 1].form.mark = Mark.none;
      }
      if (this.accept(candidate, this.tone, key)) return true;
    }
    for (let i = run.vowelEnd - 1; i >= run.onsetEnd; i -= 1) {
      if (targets(this.letters[i].form) && this.letters[i].form.mark === Mark.circumflex) {
        const candidate = this.letters.map((l) => ({ form: { ...l.form }, upper: l.upper }));
        candidate[i].form.mark = Mark.none;
        this.letters = candidate;
        this.undo(key);
        return true;
      }
    }
    return false;
  }

  applyQuickTelexW(key) {
    const run = this.vowelsRange();
    if (run.vowelEnd <= run.onsetEnd) return false;
    const first = run.onsetEnd;
    let baseIndex;
    if (formEq(this.letters[first].form, F_I) || formEq(this.letters[first].form, F_Y)) {
      baseIndex = first;
    } else if (run.vowelEnd - run.onsetEnd >= 2 && formEq(this.letters[first].form, F_U) && formEq(this.letters[first + 1].form, F_Y)) {
      baseIndex = first + 1;
    } else {
      return false;
    }
    const tailCount = run.vowelEnd - baseIndex;
    if (tailCount === 1) {
      const candidate = this.letters.map((l) => ({ form: { ...l.form }, upper: l.upper }));
      candidate.splice(run.vowelEnd, 0, { form: Form('e', Mark.circumflex), upper: this.letters[baseIndex].upper });
      if (!this.accept(candidate, this.tone, key)) return false;
      this.quickWInsertion = run.vowelEnd;
      return true;
    }
    if (tailCount !== 2 || this.letters[baseIndex + 1].form.base !== 'e') return false;
    const index = baseIndex + 1;
    if (this.letters[index].form.mark === Mark.circumflex) {
      if (this.quickWInsertion === index) this.letters.splice(index, 1);
      else this.letters[index].form.mark = Mark.none;
      this.undo(key);
      return true;
    }
    if (this.letters[index].form.mark !== Mark.none) return false;
    const candidate = this.letters.map((l) => ({ form: { ...l.form }, upper: l.upper }));
    candidate[index].form.mark = Mark.circumflex;
    return this.accept(candidate, this.tone, key);
  }

  applyHornOrBreve(horn, breve, key) {
    const run = this.vowelsRange();
    const candidates = [];
    if (horn && run.vowelEnd - run.onsetEnd >= 2) {
      for (let u = run.onsetEnd; u + 1 < run.vowelEnd; u += 1) {
        if (this.letters[u].form.base === 'u' && this.letters[u + 1].form.base === 'o') {
          const m0 = this.letters[u].form.mark, m1 = this.letters[u + 1].form.mark;
          const ok0 = m0 === Mark.none || m0 === Mark.horn;
          const ok1 = m1 === Mark.none || m1 === Mark.horn || m1 === Mark.circumflex;
          if (ok0 && ok1 && !(m0 === Mark.horn && m1 === Mark.horn)) {
            const candidate = this.letters.map((l) => ({ form: { ...l.form }, upper: l.upper }));
            candidate[u].form.mark = Mark.horn;
            candidate[u + 1].form.mark = Mark.horn;
            candidates.push(candidate);
          }
        }
      }
    }
    for (let index = run.vowelEnd - 1; index >= run.onsetEnd; index -= 1) {
      const f = this.letters[index].form;
      let mark;
      if (f.base === 'a' && breve) mark = Mark.breve;
      else if ((f.base === 'o' || f.base === 'u') && horn) mark = Mark.horn;
      else continue;
      if (f.mark === mark) continue;
      const candidate = this.letters.map((l) => ({ form: { ...l.form }, upper: l.upper }));
      candidate[index].form.mark = mark;
      candidates.push(candidate);
    }
    for (const candidate of candidates) {
      if (this.accept(candidate, this.tone, key)) return true;
    }

    if (this.standaloneW !== null && this.standaloneW < this.letters.length
        && formEq(this.letters[this.standaloneW].form, Form('u', Mark.horn))) {
      this.letters.splice(this.standaloneW, 1);
      this.undo(key);
      return true;
    }
    const undoable = (mark) => (horn && mark === Mark.horn) || (breve && mark === Mark.breve);
    let hasUndoable = false;
    for (let i = run.onsetEnd; i < run.vowelEnd; i += 1) if (undoable(this.letters[i].form.mark)) hasUndoable = true;
    if (hasUndoable) {
      for (let i = run.onsetEnd; i < run.vowelEnd; i += 1) {
        if (undoable(this.letters[i].form.mark)) this.letters[i].form.mark = Mark.none;
      }
      this.undo(key);
      return true;
    }
    if (horn && breve && this.options.standaloneW) {
      const letter = { form: Form('u', Mark.horn), upper: byteOf(key) >= 0x41 && byteOf(key) <= 0x5A };
      if (this.accept([...this.letters, letter], this.tone, key)) {
        this.standaloneW = this.letters.length - 1;
        return true;
      }
    }
    return false;
  }

  applyStroke(key) {
    const first = this.letters[0];
    if (!first || first.form.base !== 'd') return false;
    if (first.form.mark === Mark.stroke) {
      this.letters[0].form.mark = Mark.none;
      this.undo(key);
      return true;
    }
    const candidate = this.letters.map((l) => ({ form: { ...l.form }, upper: l.upper }));
    candidate[0].form.mark = Mark.stroke;
    return this.accept(candidate, this.tone, key);
  }

  accept(candidate, candidateTone, key) {
    if (this.options.spellCheck && !isPlausiblePrefix(candidate.map((l) => l.form), candidateTone)) return false;
    this.letters = candidate;
    this.tone = candidateTone;
    this.keys.push(key);
    return true;
  }

  undo(key) {
    this.text = Array.from(this.render(this.letters, this.tone));
    this.mode = 'literal';
    this.didExplicitUndo = true;
    this.standaloneW = null;
    this.quickWInsertion = null;
    this.quickStartBase = null;
    this.appendLiteral(key);
  }

  appendLiteral(key) {
    this.keys.push(key);
    this.text.push(key);
    if (this.text.length < this.keys.length && this.options.keepEnglishWords
        && this.options.inputMethod === 'telex' && keepsRepeatedToneKey(this.keys)) {
      this.text = this.keys.slice();
    }
  }

  append(letter, key, glyphTone = Tone.level) {
    this.letters.push(letter);
    if (glyphTone !== Tone.level && this.tone === Tone.level) this.tone = glyphTone;
    this.keys.push(key);
    if (!this.options.spellCheck || isPlausiblePrefix(this.letters.map((l) => l.form), this.tone)) return;
    const shown = this.render(this.letters, this.tone);
    const typed = this.keys.join('');
    if (this.options.restoreInvalidWords && shown !== typed && this.letters.some((l) => isVowel(l.form))) {
      this.mode = 'restored';
    } else {
      this.text = Array.from(shown);
      this.mode = 'literal';
    }
    this.standaloneW = null;
    this.quickWInsertion = null;
    this.quickStartBase = null;
    this.recoverTranspositionIfNeeded();
  }

  recoverTranspositionIfNeeded() {
    if (!this.options.spellCheck || !this.options.smartTypoRecovery || this.options.inputMethod !== 'telex'
        || this.didExplicitUndo || this.keys.length < 4 || this.keys.length > 10) return false;
    let rawLower = '';
    for (const ch of this.keys) {
      const b = byteOf(ch);
      if (!isAsciiLetter(b)) return false;
      rawLower += String.fromCharCode(lowerByte(b));
    }
    if (protectedTranspositions.has(rawLower) || englishWordsSet.has(rawLower)) return false;

    const candidates = [];
    const count = this.keys.length;
    for (let i = 1; i < count - 1; i += 1) {
      const b0 = byteOf(this.keys[i]), b1 = byteOf(this.keys[i + 1]);
      if (b0 < 0 || b1 < 0) return false;
      const a = String.fromCharCode(lowerByte(b0)), b = String.fromCharCode(lowerByte(b1));
      if ((a === 'g' && b === 'n') || (a === 'h' && b === 'n') || (a === 'h' && b === 'c')) {
        const swapped = this.keys.slice();
        [swapped[i], swapped[i + 1]] = [swapped[i + 1], swapped[i]];
        candidates.push(swapped);
      }
      if (a === 'i' && b === 'o') {
        const prevB = byteOf(this.keys[i - 1]);
        if (prevB >= 0) {
          const prev = String.fromCharCode(lowerByte(prevB));
          if (prev === 'u') {
            const swapped = this.keys.slice();
            [swapped[i], swapped[i + 1]] = [swapped[i + 1], swapped[i]];
            candidates.push(swapped);
          } else if (prev === 'w' && i >= 2) {
            const prev2B = byteOf(this.keys[i - 2]);
            if (prev2B >= 0 && String.fromCharCode(lowerByte(prev2B)) === 'u') {
              const reordered = this.keys.slice();
              const wChar = reordered[i - 1];
              reordered[i - 1] = reordered[i + 1];
              reordered[i] = reordered[i];
              reordered[i + 1] = wChar;
              candidates.push(reordered);
            }
          }
        }
      }
    }

    for (const seq of candidates) {
      const probe = new Composer({ ...this.options, smartTypoRecovery: false });
      let allAccepted = true;
      for (const ch of seq) {
        if (!probe.type(ch)) { allAccepted = false; break; }
      }
      if (!allAccepted || probe.mode !== 'vietnamese') continue;
      const hasDiacritic = probe.tone !== Tone.level || probe.letters.some((l) => l.form.mark !== Mark.none);
      if (!hasDiacritic) continue;
      const checkLetters = probe.letters.map((l) => ({ form: { ...l.form }, upper: l.upper }));
      Composer.writeOpenUo(checkLetters);
      if (!isCompleteSyllable(checkLetters.map((l) => l.form), probe.tone)) continue;

      this.mode = 'vietnamese';
      this.letters = probe.letters;
      this.tone = probe.tone;
      this.standaloneW = probe.standaloneW;
      this.quickWInsertion = probe.quickWInsertion;
      this.quickStartBase = probe.quickStartBase;
      this.text = [];
      return true;
    }
    return false;
  }

  resume(word) {
    if (!this.isEmpty() || !word) return false;
    for (const character of Array.from(word)) {
      const b = byteOf(character);
      if (isAsciiLetter(b)) {
        this.append({ form: Form(String.fromCharCode(lowerByte(b))), upper: b >= 0x41 && b <= 0x5A }, character);
      } else if (parseGlyph(character)) {
        const p = parseGlyph(character);
        this.append({ form: p.form, upper: p.upper }, character, p.tone);
      } else {
        return false;
      }
      if (this.mode !== 'vietnamese') return false;
    }
    return this.display() === word;
  }

  deleteBackward() {
    if (this.mode === 'restored') {
      if (!this.keys.length) return false;
      const remaining = this.keys.slice(0, -1);
      this.resetSelf();
      for (const key of remaining) this.type(key);
      return true;
    }
    if (this.mode === 'literal') {
      if (!this.text.length) return false;
      this.text.pop();
      this.keys = this.text.slice();
      if (!this.text.length) this.resetSelf();
      return true;
    }
    if (!this.letters.length) return false;
    const ti = this.tone === Tone.level ? null : toneIndex(this.letters, this.options.toneStyle);
    this.letters.pop();
    if (ti === this.letters.length || !this.letters.some((l) => isVowel(l.form))) this.tone = Tone.level;
    if (this.standaloneW !== null && this.standaloneW >= this.letters.length) this.standaloneW = null;
    if (this.quickWInsertion !== null && this.quickWInsertion >= this.letters.length) this.quickWInsertion = null;
    if (this.letters.length < 2) this.quickStartBase = null;
    this.keys = Array.from(this.render(this.letters, this.tone));
    if (!this.letters.length) this.resetSelf();
    return true;
  }

  resetSelf() {
    const opts = this.options;
    this.mode = 'vietnamese';
    this.letters = [];
    this.tone = Tone.level;
    this.keys = [];
    this.text = [];
    this.standaloneW = null;
    this.quickWInsertion = null;
    this.quickStartBase = null;
    this.didExplicitUndo = false;
    this.options = opts;
  }

  finish() {
    const savedOptions = this.options;
    try {
      if (this.mode === 'restored') {
        const typed = this.keys.join('');
        return { text: typed, keys: typed, vietnamese: null };
      }
      if (this.mode === 'literal') {
        return { text: this.text.join(''), keys: this.keys.join(''), vietnamese: null };
      }
      if (!this.letters.length) return null;
      const final = this.letters.map((l) => ({ form: { ...l.form }, upper: l.upper }));
      Composer.writeOpenUo(final);
      const rendered = this.render(final, this.tone);
      const typed = this.keys.join('');
      const isWord = isCompleteSyllable(final.map((l) => l.form), this.tone);
      const keep = isWord || rendered === typed || !final.some((l) => isVowel(l.form));
      const restore = this.options.spellCheck && this.options.restoreInvalidWords && !keep;
      return { text: restore ? typed : rendered, keys: typed, vietnamese: isWord ? rendered : null };
    } finally {
      this.options = savedOptions;
      this.resetSelf();
    }
  }

  static writeOpenUo(letters) {
    const formsArr = letters.map((l) => l.form);
    const parts = segments(formsArr);
    const count = parts.vowelEnd - parts.onsetEnd;
    if (count !== 2 || parts.vowelEnd !== letters.length) return;
    if (formEq(formsArr[parts.onsetEnd], Form('u', Mark.horn)) && formEq(formsArr[parts.onsetEnd + 1], Form('o', Mark.horn))) {
      letters[parts.onsetEnd].form.mark = Mark.none;
    }
  }

  render(letters, tone) {
    const ti = tone === Tone.level ? null : toneIndex(letters, this.options.toneStyle);
    return letters.map((l, i) => glyphChar(l.form, l.upper, i === ti ? tone : Tone.level)).join('');
  }
}

function resemblesCellReference(keysArr) {
  if (keysArr.length < 2 || keysArr.length > 4) return false;
  if (!'12345'.includes(keysArr[keysArr.length - 1])) return false;
  return keysArr.slice(0, -1).every((c) => isAsciiLetter(byteOf(c)) && byteOf(c) >= 0x41 && byteOf(c) <= 0x5A);
}

const TELEX_MODIFIER_CHARS = new Set(['s', 'f', 'r', 'x', 'j', 'z', 'w', 'a', 'e', 'o', 'd']);

function resemblesCamelCase(keys) {
  const utf8 = Array.from(new TextEncoder().encode(keys));
  if (utf8.length < 3) return false;
  let prev = utf8[0];
  for (let idx = 1; idx < utf8.length; idx += 1) {
    const curr = utf8[idx];
    if (prev >= 0x61 && prev <= 0x7A && curr >= 0x41 && curr <= 0x5A) {
      const currLower = curr + 32;
      if (prev !== currLower) {
        const isTelexMod = TELEX_MODIFIER_CHARS.has(String.fromCharCode(currLower));
        if (!isTelexMod || idx + 1 < utf8.length) return true;
      }
    }
    prev = curr;
  }
  return false;
}

export class VitekEngine {
  constructor(options = defaultOptions()) {
    this.options = { ...options, customEnglishWords: options.customEnglishWords || new Set() };
    this.habits = { telexScore: 0, vniScore: 0 };
    this.contextHint = 'automatic';
    this.previousLanguage = null;
    this.composer = new Composer({ ...this.options });
  }

  get isComposing() { return !this.composer.isEmpty(); }
  get composition() { return this.prefersLiteralReading() ? this.composer.keys.join('') : this.composer.display(); }
  get rawKeys() { return this.composer.keys.join(''); }

  prefersQuickEnglishReading() {
    return this.options.quickTelexW && this.options.keepEnglishWords
      && this.composer.options.inputMethod === 'telex' && this.composer.mode === 'vietnamese'
      && this.composer.keys.length === 4 && this.rawKeys.toLowerCase() === 'view';
  }

  prefersLiteralReading() {
    if (this.prefersQuickEnglishReading()) return true;
    if (this.options.keepEnglishWords && this.options.customEnglishWords.size) {
      if (this.options.customEnglishWords.has(this.rawKeys.toLowerCase())) return true;
    }
    const automatic = this.options.automaticallyDetectsMethod;
    if (!automatic && this.previousLanguage !== 'english' && this.contextHint !== 'english') return false;
    if (this.composer.keys.length > 7) return false;
    if (automatic && resemblesCellReference(this.composer.keys)) return this.habits.vniScore <= 0;
    if (!this.options.keepEnglishWords || this.composer.options.inputMethod !== 'telex') return false;
    let keys = '';
    for (const ch of this.composer.keys) {
      const b = byteOf(ch);
      if (!isAsciiLetter(b)) return false;
      keys += String.fromCharCode(lowerByte(b));
    }
    if (automatic && habitsSets.englishCues.has(keys)) return true;
    if (habitsSets.codeSwitchAmbiguous.has(keys)) {
      if (this.previousLanguage !== null) return this.previousLanguage === 'english';
      return this.contextHint === 'english';
    }
    if (!habitsSets.ambiguous.has(keys)) return false;
    if (this.previousLanguage !== null) return this.previousLanguage === 'english';
    if (this.contextHint === 'english') return true;
    if (this.contextHint === 'vietnamese') return false;
    return this.habits.telexScore <= 0 && !habitsSets.needsEnglishContext.has(keys);
  }

  habitsObserve(ev) {
    const clamp = (v) => Math.max(-3, Math.min(3, v));
    this.habits.telexScore = clamp(this.habits.telexScore + (ev === 'telex' ? 1 : -1));
    this.habits.vniScore = clamp(this.habits.vniScore + (ev === 'vni' ? 1 : -1));
  }

  followSpace(text, source) {
    if (!this.options.keepEnglishWords) return;
    const utf8AllAscii = Array.from(text).every((c) => isAsciiLetter(byteOf(c)));
    if (!utf8AllAscii) {
      if (Array.from(text).length && Array.from(text).every((c) => /^\p{L}$/u.test(c)) && Array.from(text).some((c) => parseGlyph(c) && byteOf(c) < 0)) {
        this.previousLanguage = 'vietnamese';
      }
      return;
    }
    const lower = text.toLowerCase();
    if (habitsSets.vietnameseCues.has(lower)) this.previousLanguage = 'vietnamese';
    else if (text === 'I' || habitsSets.englishCues.has(lower) || habitsSets.ambiguous.has(lower) || englishWordsSet.has(lower)) {
      this.previousLanguage = 'english';
    } else if (text === source.keys && utf8ByteCount(text) > 1 && source.vietnamese === null) {
      this.previousLanguage = 'english';
    }
  }

  restoreRawKeys() {
    if (this.composer.isEmpty()) return null;
    const raw = this.rawKeys;
    this.reset();
    return raw;
  }

  type(key) {
    if (this.prefersQuickEnglishReading() && isAsciiLetter(byteOf(key)) && key.toLowerCase() !== 'w') {
      this.composer.keepLiteral();
    }
    const b = byteOf(key);
    if (this.options.automaticallyDetectsMethod && b >= 48 && b <= 57 && !this.composer.isEmpty()) {
      if (this.composer.options.inputMethod === 'telex'
          && (this.composer.mode === 'vietnamese' || this.composer.mode === 'literal')
          && this.composer.keys.length <= 32
          && this.composer.keys.every((c) => isAsciiLetter(byteOf(c)))) {
        const vniOpts = { ...this.options, inputMethod: 'vni' };
        const candidate = new Composer(vniOpts);
        for (const letter of this.composer.keys) candidate.type(letter);
        if (candidate.type(key)) {
          this.composer = candidate;
          return true;
        }
      } else if (this.composer.options.inputMethod === 'vni') {
        const lastKey = this.composer.keys[this.composer.keys.length - 1];
        const consecutive = '12345'.includes(lastKey) && '12345'.includes(key);
        if (!consecutive && this.composer.type(key)) return true;
      }
      this.composer.keepLiteralAppending(key);
      return true;
    }
    return this.composer.type(key);
  }

  deleteBackward() {
    if (!this.isComposing) this.previousLanguage = null;
    if (this.prefersLiteralReading()) {
      const remaining = this.composer.keys.slice(0, -1);
      this.composer = new Composer({ ...this.options });
      for (const key of remaining) this.composer.type(key);
      if (this.composition !== remaining.join('')) this.composer.keepLiteral();
      return true;
    }
    const deleted = this.composer.deleteBackward();
    if (this.composer.isEmpty()) this.composer.options = { ...this.options };
    return deleted;
  }

  finish() {
    const method = this.composer.options.inputMethod;
    const keepLiteral = this.prefersLiteralReading();
    this.previousLanguage = null;
    const cellReference = this.options.automaticallyDetectsMethod && resemblesCellReference(this.composer.keys);
    const word = this.composer.finish();
    this.composer.options = { ...this.options };
    if (!word) return null;
    if (keepLiteral) word.text = word.keys;
    if (this.options.automaticallyDetectsMethod) {
      const keys = word.keys.toLowerCase();
      let evidence = null;
      if (!cellReference && !habitsSets.ambiguous.has(keys) && !habitsSets.codeSwitchAmbiguous.has(keys)) {
        if (englishWordsSet.has(keys) || habitsSets.englishCues.has(keys)) evidence = 'english';
        else if (word.text === word.vietnamese && word.text !== word.keys && Array.from(word.keys).every((c) => byteOf(c) >= 0)) {
          evidence = method === 'telex' ? 'telex' : 'vni';
        }
      }
      if (evidence) this.habitsObserve(evidence);
    }
    if (word.text !== word.keys) {
      if (englishKeepsKeys(word.keys, this.options)
          || (this.options.keepEnglishWords
              && (this.options.customEnglishWords.has(word.keys.toLowerCase()) || resemblesCamelCase(word.keys)))) {
        word.text = word.keys;
      }
    }
    return word;
  }

  resume(word) {
    const probe = new Composer({ ...this.options });
    for (const character of Array.from(word)) {
      const b = byteOf(character);
      if (isAsciiLetter(b)) probe.append({ form: Form(String.fromCharCode(lowerByte(b))), upper: b >= 0x41 && b <= 0x5A }, character);
      else if (parseGlyph(character)) {
        const p = parseGlyph(character);
        probe.append({ form: p.form, upper: p.upper }, character, p.tone);
      } else return false;
      if (probe.mode !== 'vietnamese') return false;
    }
    if (probe.display() !== word) return false;
    this.composer = probe;
    this.previousLanguage = null;
    return true;
  }

  reset() {
    this.previousLanguage = null;
    this.composer = new Composer({ ...this.options });
  }
}

function utf8ByteCount(s) { return new TextEncoder().encode(s).length; }

const TECHNICAL_CONNECTORS = new Set(['_', '/', '\\', '@', '$', '#', ':']);
const isWs = (ch) => /\s/.test(ch) || ch === '\n' || ch === '\r';

export class InputSession {
  constructor({ engine = new VitekEngine(defaultOptions({ automaticallyDetectsMethod: true })), shortcuts = {} } = {}) {
    this.engine = engine;
    this.shortcuts = shortcuts;
    this.shortcutKeys = Object.keys(shortcuts).map((k) => k.toLowerCase());
    this.inTechnicalToken = false;
    this.marked = '';
  }

  handle(event) {
    switch (event.type) {
      case 'character': {
        const key = event.value;
        if (isWs(key)) this.inTechnicalToken = false;
        else if (this.inTechnicalToken) {
          if (/^\p{L}$/u.test(key) || /^\p{N}$/u.test(key) || TECHNICAL_CONNECTORS.has(key) || key === '.' || key === '-') {
            return { commands: [], passThrough: true };
          }
          this.inTechnicalToken = false;
        }
        if (this.engine.type(key)) {
          const comp = this.engine.composition;
          const cmds = comp !== this.marked ? [{ type: 'mark', text: comp }] : [];
          this.marked = comp;
          return { commands: cmds, passThrough: false };
        }
        const hadWord = this.engine.isComposing;
        const cmds = this.finishCommands(key === ' ');
        if (TECHNICAL_CONNECTORS.has(key) || (key === '.' && hadWord)) this.inTechnicalToken = true;
        return { commands: cmds, passThrough: true };
      }
      case 'backspace': {
        if (this.inTechnicalToken) {
          this.inTechnicalToken = false;
          return { commands: [], passThrough: true };
        }
        if (this.engine.deleteBackward()) {
          const comp = this.engine.composition;
          this.marked = comp;
          return { commands: [{ type: 'mark', text: comp }], passThrough: false };
        }
        return { commands: [], passThrough: true };
      }
      default: {
        this.inTechnicalToken = false;
        const cmds = this.interruptCommands();
        return { commands: cmds, passThrough: true };
      }
    }
  }

  flush() { return this.finishCommands(false); }

  interruptCommands() {
    if (!this.engine.isComposing) {
      const had = this.marked.length > 0;
      this.marked = '';
      return had ? [{ type: 'mark', text: '' }] : [];
    }
    const visible = this.engine.composition;
    this.engine.reset();
    this.marked = '';
    return visible ? [{ type: 'insert', text: visible }] : [];
  }

  restoreRawKeys() {
    this.inTechnicalToken = false;
    this.marked = '';
    const raw = this.engine.restoreRawKeys();
    return raw ? [{ type: 'insert', text: raw }] : [];
  }

  discard() {
    this.engine.reset();
    this.marked = '';
    this.inTechnicalToken = false;
  }

  finishCommands(followedBySpace) {
    const word = this.engine.finish();
    const prevMarked = this.marked;
    this.marked = '';
    if (!word) return prevMarked ? [{ type: 'mark', text: '' }] : [];
    let expanded = word.text;
    const keys = Object.keys(this.shortcuts);
    if (keys.length) {
      const hit = this.shortcuts[word.text] ?? this.shortcuts[word.text.toLowerCase()] ?? this.shortcuts[word.keys] ?? this.shortcuts[word.keys.toLowerCase()];
      if (typeof hit === 'string') expanded = hit;
    }
    if (followedBySpace) this.engine.followSpace(expanded, word);
    return [{ type: 'insert', text: expanded }];
  }
}
