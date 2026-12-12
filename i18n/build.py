#!/usr/bin/env python3
"""Builds the app translations from i18n/strings.json.

    python3 i18n/build.py           check strings.json, then write both apps' tables
    python3 i18n/build.py --check   check only; exits 1 if anything is missing or out of date
    python3 i18n/build.py --format  also rewrite strings.json in its one-line-per-key layout

It writes:
  index.html                          the block between /* I18N:BEGIN */ and /* I18N:END */
  flutter_app/lib/i18n_strings.dart   the same tables for the Flutter app

Checks: every key has en, hi and mr; every language has the same {placeholders};
no text holds < or & (the web app puts some strings into innerHTML); every key
the disease table and the fromEnglish lists name exists; no two keys in one
fromEnglish list share their English text.
"""
import json
import pathlib
import re
import sys
from collections import OrderedDict

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / 'i18n' / 'strings.json'
HTML = ROOT / 'index.html'
DART = ROOT / 'flutter_app' / 'lib' / 'i18n_strings.dart'
LANGS = ('en', 'hi', 'mr')
BEGIN, END = '/* I18N:BEGIN */', '/* I18N:END */'


def load():
    return json.loads(SRC.read_text(encoding='utf-8'), object_pairs_hook=OrderedDict)


def check(d):
    errs = []
    S = d['strings']
    ph = re.compile(r'\{(\w+)\}')
    for k, v in S.items():
        if not re.fullmatch(r'[A-Za-z][A-Za-z0-9]*', k):
            errs.append(f'{k}: key must be letters and digits')
        for l in LANGS:
            if not isinstance(v.get(l), str) or not v[l].strip():
                errs.append(f'{k}: no {l} text')
        if set(v) - set(LANGS):
            errs.append(f'{k}: unknown language {sorted(set(v) - set(LANGS))}')
        if all(isinstance(v.get(l), str) for l in LANGS):
            want = sorted(ph.findall(v['en']))
            for l in LANGS[1:]:
                if sorted(ph.findall(v[l])) != want:
                    errs.append(f'{k}: {l} placeholders {sorted(ph.findall(v[l]))} differ from en {want}')
            for l in LANGS:
                if '<' in v[l] or '&' in v[l]:
                    errs.append(f'{k}: {l} text has < or &')
    for label, keys in d['diseases'].items():
        for x in keys:
            if x and x not in S:
                errs.append(f'diseases[{label}]: unknown key {x}')
    for cat, keys in d['fromEnglish'].items():
        if cat.startswith('_'):
            continue
        seen = {}
        for x in keys:
            if x not in S:
                errs.append(f'fromEnglish.{cat}: unknown key {x}')
                continue
            en = S[x]['en']
            if en in seen and seen[en] != x:
                errs.append(f'fromEnglish.{cat}: {x} and {seen[en]} share "{en}"')
            seen[en] = x
    return errs


def reverse(d):
    S = d['strings']
    return {cat: OrderedDict((S[k]['en'], k) for k in keys)
            for cat, keys in d['fromEnglish'].items() if not cat.startswith('_')}


def js_block(d):
    j = lambda o: json.dumps(o, ensure_ascii=False, separators=(',', ':'))
    lines = [BEGIN, '// Built by i18n/build.py from i18n/strings.json. Edit that file, not this block.', 'const STR={']
    lines += [f'{j(k)}:{j(v)},' for k, v in d['strings'].items()]
    lines.append('};')
    lines.append('const DIS=' + j(d['diseases']) + ';')
    lines.append('const FROM_EN=' + j(reverse(d)) + ';')
    lines.append(END)
    return '\n'.join(lines)


def dart_str(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$').replace('\n', '\\n') + "'"


def dart_file(d):
    out = ['// Built by i18n/build.py from i18n/strings.json. Edit that file, not this one.',
           '// dart format off', '',
           '/// Every user-visible string, keyed, in English, Hindi and Marathi.',
           'const kStrings = <String, Map<String, String>>{']
    for k, v in d['strings'].items():
        out.append(f"  {dart_str(k)}: {{{', '.join(f'{dart_str(l)}: {dart_str(v[l])}' for l in LANGS)}}},")
    out += ['};', '', '/// Model label to (crop key, disease name key, advice key or empty).',
            'const kDiseaseKeys = <String, (String, String, String)>{']
    for label, (c, n, a) in d['diseases'].items():
        out.append(f'  {dart_str(label)}: ({dart_str(c)}, {dart_str(n)}, {dart_str(a)}),')
    out += ['};', '', '/// English text stored in Firebase back to its key, by kind.',
            'const kFromEnglish = <String, Map<String, String>>{']
    for cat, m in reverse(d).items():
        out.append(f'  {dart_str(cat)}: {{')
        out += [f'    {dart_str(en)}: {dart_str(k)},' for en, k in m.items()]
        out.append('  },')
    out += ['};', '']
    return '\n'.join(out)


def formatted(d):
    j = lambda o: json.dumps(o, ensure_ascii=False)
    out = ['{', f' "_about": {j(d["_about"])},', ' "strings": {']
    items = list(d['strings'].items())
    for i, (k, v) in enumerate(items):
        out.append(f'  {j(k)}: {j(v)}' + (',' if i < len(items) - 1 else ''))
    out.append(' },')
    out.append(' "diseases": {')
    items = list(d['diseases'].items())
    for i, (k, v) in enumerate(items):
        out.append(f'  {j(k)}: {j(v)}' + (',' if i < len(items) - 1 else ''))
    out.append(' },')
    out.append(' "fromEnglish": {')
    items = list(d['fromEnglish'].items())
    for i, (k, v) in enumerate(items):
        out.append(f'  {j(k)}: {j(v)}' + (',' if i < len(items) - 1 else ''))
    out.append(' }')
    out.append('}')
    return '\n'.join(out) + '\n'


def main():
    args = set(sys.argv[1:])
    d = load()
    errs = check(d)
    if errs:
        print('\n'.join(errs))
        sys.exit(1)
    if '--format' in args:
        SRC.write_text(formatted(d), encoding='utf-8')
    html = HTML.read_text(encoding='utf-8')
    if html.count(BEGIN) != 1 or html.count(END) != 1:
        sys.exit('index.html needs exactly one I18N:BEGIN and one I18N:END marker')
    a, b = html.index(BEGIN), html.index(END) + len(END)
    new_html = html[:a] + js_block(d) + html[b:]
    new_dart = dart_file(d)
    if '--check' in args:
        stale = [p.name for p, new in ((HTML, new_html), (DART, new_dart))
                 if not p.exists() or p.read_text(encoding='utf-8') != new]
        if stale:
            print('Out of date, run python3 i18n/build.py:', ', '.join(stale))
            sys.exit(1)
        print(f'OK: {len(d["strings"])} strings in {", ".join(LANGS)}')
        return
    HTML.write_text(new_html, encoding='utf-8')
    DART.write_text(new_dart, encoding='utf-8')
    print(f'Wrote {len(d["strings"])} strings to index.html and {DART.relative_to(ROOT)}')


if __name__ == '__main__':
    main()
