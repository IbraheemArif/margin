#!/usr/bin/env python3
"""Checks the answers against the finished PDF only (it never looks at the HTML).
1. Every place stands on its page, and that often. 2. After all places are taken away, nothing of a
detail is left: each part of a name, each number without its spaces, its last four, each street,
postcode and email. 3. Every trap really stands there."""
import json, re, subprocess, sys, glob, os, unicodedata
HERE = os.path.dirname(os.path.abspath(__file__)); PAPERS = os.path.dirname(HERE)
PDF = os.environ.get('PDFTOOL', '')
L = r'[^\W_]'
GONE = '\u25a0'

def pages_of(pdf, how='text'):
    text = subprocess.check_output([PDF, how, pdf], stderr=subprocess.DEVNULL).decode()
    return json.loads(re.sub('[\ufb00-\ufb06]', lambda m: unicodedata.normalize('NFKC', m.group()), text))

def plain(s):
    """Without accents, and as long as before."""
    return ''.join((unicodedata.normalize('NFD', c)[0] if len(c) == 1 else c) for c in s).replace('ł', 'l').replace('Ł', 'L')

def pattern(text, edges=True):
    chars = [c for c in text if not c.isspace()]
    out = r'\s*'.join('[\'’]' if c in "'’" else '[-\u2010\u2011\u00ad]' if c == '-' else re.escape(c) for c in chars)
    return re.compile((r'(?<!%s)' % L if edges else '') + out + (r'(?!%s)' % L if edges else ''))

def take(page, text):
    for edges in (True, False):
        m = pattern(text, edges).search(page)
        if m: return page[:m.start()] + GONE * (m.end() - m.start()) + page[m.end():], True
    return page, False

def all_places(a):
    seen = {}
    for part in ('mustFind', 'foundButOff', 'unclear'):
        for d in a.get(part, []):
            for p in d.get('places', []):
                owners = tuple(sorted([d['detail']] + p.get('sharedWith', [])))
                if d['detail'] == owners[0]: seen.setdefault((p['page'], tuple(p.get('lines', [p['text']])), owners), []).append(p)
    return [(k[0], line) for k, v in seen.items() for _ in v for line in k[1]]

def without_places(a, pages):
    """The text of the pages with every place taken away, and what could not be found."""
    pages, missing = list(pages), []
    written = [t for d in a['mustFind'] for t in d['written']]
    longer = [t['text'] for t in a['mustNotFind'] if any(pattern(w).search(t['text']) for w in written)]
    todo = all_places(a) + [(i + 1, t) for i, p in enumerate(pages) for t in longer for _ in pattern(t).findall(p)]
    for n, text in sorted(todo, key=lambda x: -len(x[1])):  # a shop called KIM LEE NAILS goes before KIM LEE
        pages[n - 1], ok = take(pages[n - 1], text)
        if not ok: missing.append((n, text))
    return pages, missing

def without_traps(a, pages):
    raw, pages, absent = a.get('raw', pages), list(pages), []
    firms = [{'text': d['detail']} for d in a['foundButOff'] if d['kind'] == 'company']
    for t in sorted(a['mustNotFind'] + firms, key=lambda t: -len(t['text'])):
        hit = False
        for i, p in enumerate(pages):
            pages[i], n = pattern(t['text']).subn(lambda m: GONE * len(m.group()), p); hit |= n > 0
        if not hit and not pattern(t['text']).search('\n'.join(raw)): absent.append(t['text'])
    return pages, absent

SMALL = {'de', 'la', 'da', 'du', 'dell', 'dr', 'prof', 'mme', 'sgt', 'the', 'and', 'der', 'von', 'del', 'van', 'mrs', 'miss', 'herr', 'frau'}
def looks_for(d):
    s, k = d['detail'], d['kind']; spell = [s] + d.get('written', [])
    if k == 'name':
        return {w for t in [s] for w in re.findall(r"[^\W\d_]{2,}", t) if w.lower() not in SMALL}
    if k == 'email' and 'why' in d: return set()
    if k == 'email': return {s.split('@')[0], s}
    out = set()
    if k == 'address' and 'why' in d: return {s.split(',')[0] if len(s.split(',')[0]) > 3 else s}
    if k == 'address':
        for t in spell:
            out |= {m for m in re.findall(r"[^\W\d_]{5,}", t) if m not in d.get('town', [])}
            out |= set(re.findall(r'\d{4,}|[A-Z]\d[A-Z]\s?\d[A-Z]\d|[A-Z]{1,2}\d[\dA-Z]?\s\d[A-Z]{2}', t))
        return out
    digits = re.sub(r'\W', '', s)
    if k != 'birth': return {digits, digits[-4:]} - {'0000'} if len(digits) > 4 else {digits}
    return set(d.get('written', []))

def left_over(a, pages):
    found = []; pages = [plain(p) for p in pages]
    for d in a['mustFind'] + a['unclear']:
        if 'kind' not in d: continue
        for w in map(plain, looks_for(d)):
            number = any(c.isdigit() for c in w)
            for i, p in enumerate(pages):
                if number: hits = [m for m in re.finditer(r'[\s./-]*'.join(map(re.escape, re.sub(r'\s', '', w))), p, re.I)]
                else: hits = list(re.finditer((r'(?<!%s)%s(?!%s)' % (L, re.escape(w), L)) if len(w) < 4 else re.escape(w), p, re.I))
                if not number and len(w) == 4:  # Wood in MAPLEWOOD is nothing, WOOD in P<UTOWOOD<< or an email is
                    hits = [m for m in hits if not re.match(L, p[m.start() - 1:m.start()] or ' ') and not re.match(L, p[m.end():m.end() + 1] or ' ')
                            or re.search('[@<]', re.split(r'\s', p[:m.start()])[-1] + re.split(r'\s', p[m.end():])[0])]
                for m in hits: found.append((d['detail'], w, i + 1, re.sub(r'\s+', ' ', p[max(0, m.start() - 22):m.end() + 22])))
    return found

def main():
    bad = 0; tot = [0] * 4
    for f in sorted(glob.glob(PAPERS + '/*.json')):
        a = json.load(open(f)); pdf = f[:-5] + '.pdf'; scan = a.get('scan')
        pages = pages_of(pdf, 'ocr' if scan else 'text')
        rest, missing = without_places(a, pages); a['raw'] = pages; rest, absent = without_traps(a, rest)
        over = [] if scan else left_over(a, rest)
        places = sum(len(d['places']) for d in a['mustFind'])
        row = (len(pages), len(a['mustFind']), places, len(a['mustNotFind']))
        tot = [x + y for x, y in zip(tot, row)]
        print('%-24s pages %d  details %2d  places %3d  traps %2d  unclear %d  %s' % (a['paper'], *row, len(a['unclear']),
              ('OCR read %d of %d parts' % (len(all_places(a)) - len(missing), len(all_places(a)))) if scan else 'ok' if not (missing or absent or over) else 'LOOK'))
        if scan: continue
        for n, t in missing: print('   not on page %d: %s' % (n, t))
        for t in absent: print('   trap not there: %s' % t)
        for d, w, n, c in over: print('   left on page %d: %s (of %s) in "%s"' % (n, w, d, c))
        bad += len(missing) + len(absent) + len(over)
    print('all: pages %d, details %d, places %d, traps %d' % tuple(tot)); sys.exit(1 if bad else 0)
if __name__ == '__main__': main()
