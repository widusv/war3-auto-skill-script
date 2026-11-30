# -*- coding: utf-8 -*-
import contextlib
import io
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
with contextlib.redirect_stdout(io.StringIO()):
    import build_patch as B

supported = set(B.spec_map) | set(getattr(B, 'EXTRA', {}))
rows = json.load(open(os.path.join(HERE, 'camp5_used.json'), encoding='utf-8'))
table = {t['id'] for t in json.load(open(os.path.join(HERE, 'abilities.json'), encoding='utf-8'))}
Ab = {r.get('alias', '').strip(): r for r in
      json.load(open(os.path.join(HERE, 'AbilityData.slk.json'), encoding='utf-8')) if r.get('alias')}

AUTOCAST = {'Ablo', 'Acrs', 'Afae', 'AEpa', 'Arai', 'Ahea', 'Ainf', 'Aslo'}
ITEM = {'AIdb', 'APra', 'APh2', 'AIp6', 'AIsa', 'AIpv', 'AIwb', 'AImt', 'Afak', 'Asp2'}
PASSIVE = {'Asth', 'AHab', 'Agyb', 'ACev', 'AItg', 'Assk', 'Ansk', 'Aegr', 'ACac', 'ACav',
           'ACce', 'AUts', 'Asph', 'Aspb', 'Aspo', 'Aven', 'Apig', 'AIlz', 'AIsx', 'Aihn',
           'Apak', 'Asal', 'ANde', 'ANth', 'AEev', 'Ashs', 'Aabs', 'Aasl', 'AUau', 'AUav',
           'Aoar', 'Aamk', 'Afbk', 'Awar', 'Alit', 'Aliq', 'Aimp', 'Afsh', 'Aroc', 'Aco2',
           'Aco3', 'Adec', 'Adts', 'ANcl'}
SKIP = AUTOCAST | ITEM | PASSIVE

out = {'alias': [], 'spec': [], 'skip': 0}
for r in rows:
    code, base = r['code'], r['base']
    if code in table:
        continue
    if base in SKIP:
        out['skip'] += 1
        continue
    i = Ab.get(base, {})
    rec = {'code': code, 'base': base, 'name': (i.get('comments') or ''),
           'cd': str(i.get('Cool1', '-')).strip(), 'cost': str(i.get('Cost1', '-')).strip(),
           'rng': str(i.get('Rng1', '-')).strip(), 'targs': (i.get('targs1') or ''),
           'units': r['units']}
    out['alias' if base in supported else 'spec'].append(rec)

for k in ('alias', 'spec'):
    out[k].sort(key=lambda x: x['base'])
with open(os.path.join(HERE, 'camp5_pick.json'), 'w', encoding='utf-8') as f:
    json.dump(out, f, ensure_ascii=False, indent=1)
print('alias=%d spec=%d skip=%d' % (len(out['alias']), len(out['spec']), out['skip']))
