#!/usr/bin/env python3
import argparse
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def quoted_strings(text):
    return re.findall(r'"([^"\\]*)"', re.sub(r'//[^\n]*', '', text))


def inventory():
    orthography = (ROOT / 'Sources/VitekEngine/Orthography.swift').read_text(encoding='utf-8')
    english = (ROOT / 'Sources/VitekEngine/EnglishWords.swift').read_text(encoding='utf-8')
    habits = (ROOT / 'Sources/VitekEngine/TypingHabits.swift').read_text(encoding='utf-8')
    composer = (ROOT / 'Sources/VitekEngine/Composer.swift').read_text(encoding='utf-8')
    wordlist = (ROOT / 'Sources/VitekEngine/EnglishWordList.swift').read_text(encoding='utf-8').split('"""')[1]
    result = {
        'onsets': quoted_strings(orthography.split('static let onsets:')[1].split('].map(forms)')[0]),
        'rhymes': quoted_strings(orthography.split('static let rhymes:')[1].split('].map(forms)')[0]),
        'englishWords': sorted(set(wordlist.split()) | set(quoted_strings(english.split('repeatedToneKeyWords:')[1].split(']')[0]))),
        'repeatedEnglish': quoted_strings(english.split('repeatedToneKeyWords:')[1].split(']')[0]),
        'protectedTranspositions': quoted_strings(composer.split('transpositionProtectedEnglish:')[1].split(']')[0]),
    }
    for key in ['needsEnglishContext', 'vietnameseCues', 'ambiguous', 'codeSwitchAmbiguous', 'englishCues']:
        result[key] = quoted_strings(habits.split(f'static let {key}')[1].split(']')[0])
    result['ambiguous'] = sorted(set(result['ambiguous']) | set(result['needsEnglishContext']))
    return result


def fixture_keys(data):
    keys = [
        ('presetMix', 'vieetj vie65t reset server userName github.com ', True),
        ('presetToneModern', 'Hoaf binhf khoer manhj ', True),
        ('presetToneTraditional', 'Hoaf binhf khoer manhj ', False),
        ('presetCode', 'Tooi code Swift treen macOS vaf iPadOS ', True),
        ('telexBasic', 'Tooi yeeu tieengs Vieetj Nam ', True),
        ('vniBasic', 'Tie6ng1 Vie65t Nam ', True),
        ('uowHorn', 'huowng tuoongw ddwowcj nguwowif ', True),
        ('undoTone', 'vieetjj ', True), ('undoCircumflex', 'aaa ', True),
        ('undoStroke', 'ddd ', True), ('undoW', 'ww ', True), ('undoVNI', 'a66 ', True),
        ('digitsLiteral', 'var1 win10 iso27001 ', True),
        ('restoreInvalid', 'banana camera add ', True),
        ('oaOeUyModern', 'hoaf khoer thuys ', True),
        ('oaOeUyTraditional', 'hoaf khoer thuys ', False),
        ('backspaceDisplayed', 'vieetj⌫', True),
        ('techBypass', 'SwiftUI snake_case https://github.com/luongbinhf/viTek ', True),
    ]
    seen = {(item[1], item[2]) for item in keys}
    for file in sorted((ROOT / 'Tests/VitekEngineTests').glob('*.swift')):
        text = file.read_text(encoding='utf-8')
        for raw in re.findall(r'\("([^"\\]*)",\s*"[^"\\]*"', text):
            if not raw or any(c in raw for c in '\n\r[]{}'):
                continue
            for modern in (True, False):
                script = raw + ' '
                if (script, modern) not in seen:
                    seen.add((script, modern))
                    keys.append((f'{file.stem}.{len(keys)}', script, modern))
    for raw in data['englishWords']:
        script = raw + ' '
        if (script, True) not in seen:
            seen.add((script, True))
            keys.append((f'english.{raw}', script, True))
    return keys


def generated_files():
    data = inventory()
    encoded = json.dumps(data, ensure_ascii=False, indent=2)
    subprocess.run(['swift', 'build', '--product', 'vitek'], cwd=ROOT, check=True)
    binary = subprocess.check_output(['swift', 'build', '--show-bin-path'], cwd=ROOT, text=True).strip() + '/vitek'
    keys = fixture_keys(data)
    outputs = {}
    for modern in (True, False):
        batch = [item for item in keys if item[2] == modern]
        output = subprocess.check_output([binary] + ([] if modern else ['--traditional']),
                                         input=''.join(item[1] + '\n' for item in batch), text=True)
        lines = output.splitlines()
        if len(lines) != len(batch):
            raise RuntimeError('CLI fixture line count differs from input')
        outputs.update({(item[1], modern): line for item, line in zip(batch, lines)})
    vectors = [{'name': name, 'keys': raw, 'modernTone': modern, 'expected': outputs[(raw, modern)]}
               for name, raw, modern in keys]
    return {
        ROOT / 'site/engine-data.mjs': (
            '// Generated from Sources/VitekEngine by scripts/generate_site_data.py.\n'
            f'export const engineData = {encoded};\n'
        ),
        ROOT / 'scripts/site_test_vectors.json': json.dumps(vectors, ensure_ascii=False, indent=2) + '\n',
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    for path, content in generated_files().items():
        if args.check:
            if not path.exists() or path.read_text(encoding='utf-8') != content:
                raise SystemExit(f'Generated file is stale: {path.relative_to(ROOT)} (run python3 scripts/generate_site_data.py)')
        else:
            path.write_text(content, encoding='utf-8')
        print(f'{"Checked" if args.check else "Generated"} {path.relative_to(ROOT)}')


if __name__ == '__main__':
    main()
