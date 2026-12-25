#!/usr/bin/env python3
"""answers.py <dom.html> <name>: writes <name>.json from the hand-made marks (<u d="...">) of the paper and the
list in its <script id="answers">. Dates and amounts are only counted, in the text of the finished PDF."""
import json, re, sys, os
from html.parser import HTMLParser
import check
class Marks(HTMLParser):
    def __init__(s): super().__init__(); s.marks = []; s.over = []; s.spec = ''; s.on = False; s.tmpl = 0
    def handle_starttag(s, t, at):
        at = dict(at)
        if t == 'template': s.tmpl += 1
        if t == 'u' and 'd' in at and not s.tmpl: s.marks.append((at['d'].split(), int(at['page']), json.loads(at['lines']), 'f' in at))
        if 'data-over' in at: s.over.append(at['data-over'])
        if t == 'script' and at.get('id') == 'answers': s.on = True
    def handle_endtag(s, t):
        if t == 'template': s.tmpl -= 1
        if t == 'script': s.on = False
    def handle_data(s, d):
        if s.on: s.spec += d
MONTH = r'(?:Jan(?:uary|uar|vier)?|Feb(?:ruary|ruar)?|février|Mar(?:ch|s)?|März|Apr(?:il)?|avril|Ma[yi]|Jun[ei]?|juin|Jul[yi]?|juillet|Aug(?:ust)?|août|Sep(?:t(?:ember|embre)?)?|Oct(?:ober|obre)?|Okt(?:ober)?|Nov(?:ember|embre)?|De[cz](?:ember)?|décembre)'
MONTH = '(?:%s|%s|janvier|mars|avril|mai|juin|juillet|septembre|octobre|novembre)' % (MONTH, MONTH.upper())
DATE = r'(?<!Rev\. )\b(?:\d{4}-\d\d-\d\d|\d{1,2}[./]\d{1,2}[./]\d{2,4}|\d{1,2}(?:st|nd|rd|th|er|\.)?(?:\s+day\s+of)?\s+%s\b\.?(?:,?\s+\d{4}\b)?|%s\s+\d{1,2}\b(?:st|nd|rd|th)?(?:,?\s+\d{4}\b)?%s)'
CUR = r'(?:[$£€]|\bEUR\b|\bUSD\b|\bAUD\b)\s?\d[\d.,]*(?:[ \u202f\u00a0]\d{3}(?!\d))*|\d[\d.,\u202f\u00a0 ]*\s?(?:€|EUR\b)'
def main():
    dom, name = sys.argv[1:3]; m = Marks(); m.feed(open(dom).read()); s = json.loads(m.spec)
    if m.over: print('   %s: a page is too full: %s' % (name, m.over))
    sect = {}
    for sec in ('find', 'off', 'unclear'):
        for k, v in s.get(sec, {}).items(): sect[k] = (sec, v)
    out = {k: [] for k in sect}
    for keys, page, lines, first in m.marks:
        text = ' '.join(lines); text = re.sub(r'- (?=\S)', '-', text) if any(l.endswith('-') for l in lines) else text
        for k in keys:
            p = {'page': page, 'text': text}
            if len(lines) > 1: p['lines'] = lines
            if first: p['firstNameAlone'] = True
            if len(keys) > 1: p['sharedWith'] = [sect[o][1][1] for o in keys if o != k]
            out[k].append(p)
    a = {'paper': name, 'mustFind': [], 'foundButOff': [], 'mustNotFind': [dict(zip(('text', 'why', 'as'), t)) for t in s['not']], 'unclear': []}
    for k, (sec, v) in sect.items():
        if not out[k]: print('   %s: %s has no place' % (name, k))
        d = {'kind': v[0], 'detail': v[1]}
        if sec == 'unclear': d['why'] = v[2]
        elif sec == 'off' and len(v) > 2: d['why'] = v[2]
        elif len(v) > 2: d['town'] = v[2]
        d['written'] = list(dict.fromkeys(p['text'] for p in out[k])); d['places'] = out[k]
        a[{'find': 'mustFind', 'off': 'foundButOff', 'unclear': 'unclear'}[sec]].append(d)
    raw = check.pages_of(name + '.pdf')
    for c in s.get('companies', []):
        n = sum(len(check.pattern(c).findall(p)) for p in raw)
        if not n: print('   %s: company not there: %s' % (name, c))
        a['foundButOff'].append({'kind': 'company', 'detail': c, 'count': n})
    pages, _ = check.without_places(a, check.pages_of(name + '.pdf')); pages, _ = check.without_traps(a, pages)
    text = '\n'.join(pages)
    date = re.compile(DATE % (MONTH, MONTH, r'|\d\d/\d\d(?![/\d])' if s.get('shortDates') else ''))
    dates = date.findall(text); text = date.sub(check.GONE, text)
    money = re.findall(CUR + (r'|(?<![\d.,])\d[\d,]*\.\d\d(?![\d%p]|\s?%)' if s.get('amounts') == 'decimals' else r'|(?<![\d.,])\d[\d.]*,\d\d(?!\d)' if s.get('amounts') == 'comma' else ''), text)
    if os.environ.get('SHOW'): print(dates, money)
    for k, n in (('date', len(dates)), ('amount', len(money))):
        if n: a['foundButOff'].append({'kind': k, 'count': n})
    json.dump(a, open(name + '.json', 'w'), ensure_ascii=False, indent=1); open(name + '.json', 'a').write('\n')
main()
