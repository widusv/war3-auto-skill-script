# -*- coding: utf-8 -*-
r"""camp5_scan.py - 扫描 camp5，列出单位实际携带的自定义技能，
映射到基础技能，并与 253 条表 / camp_custom.json 比对。

沿用 camp2/camp3 的"相邻编码配对"法：w3a 里基础技能码与自定义码紧邻存放。
"""
import collections
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
CAMP = os.path.join(HERE, 'camp5')

a = open(os.path.join(CAMP, 'war3campaign.w3a'), 'rb').read()
pairs = {}
for m in re.finditer(rb'([A-Z][A-Za-z0-9]{3})(A[0-9][0-9A-Za-z]{2})', a):
    pairs.setdefault(m.group(2).decode('latin-1'), set()).add(m.group(1).decode('latin-1'))
print('w3a: custom ids seen %d' % len(pairs))

u = open(os.path.join(CAMP, 'war3campaign.w3u'), 'rb').read()
used = collections.Counter()
for m in re.finditer(rb'(?:uabi|uhab)\x01?\x03\x00\x00\x00([A-Za-z0-9,]+)\x00', u):
    for c in m.group(1).decode('latin-1').split(','):
        if c:
            used[c] += 1
print('w3u: distinct ability codes on units %d' % len(used))

table = json.load(open(os.path.join(HERE, 'abilities.json'), encoding='utf-8'))
tbl = {t['id']: t for t in table}
mapped = json.load(open(os.path.join(HERE, 'camp_custom.json'), encoding='utf-8'))
base_rows = {r.get('alias', '').strip(): r for r in
             json.load(open(os.path.join(HERE, 'AbilityData.slk.json'), encoding='utf-8'))
             if r.get('alias')}

CUSTOM = re.compile(r'^A[0-9][0-9A-Za-z]{2}$')
custom_used = sorted(c for c in used if CUSTOM.match(c))
print('custom abilities actually on units: %d' % len(custom_used))

rows = []
for c in custom_used:
    bases = sorted(pairs.get(c, []))
    best = None
    for b in bases:
        if b in tbl:
            best = b
            break
    if best is None and bases:
        best = bases[0]
    rows.append({
        'code': c,
        'bases': bases,
        'base': best,
        'base_in_table': bool(best and best in tbl),
        'mapped': mapped.get(c, ''),
        'units': used[c],
        'base_comment': (base_rows.get(best or '', {}).get('comments') or '')[:40],
    })

json.dump(rows, open(os.path.join(HERE, 'camp5_used.json'), 'w', encoding='utf-8'),
          ensure_ascii=False, indent=1)

grpA = [r for r in rows if r['code'] in tbl or r['mapped']]
grpB = [r for r in rows if not (r['code'] in tbl or r['mapped']) and r['base_in_table']]
grpC = [r for r in rows if not (r['code'] in tbl or r['mapped']) and not r['base_in_table']]

print('\n=== A 已经可用（表里有 或 已映射）: %d ===' % len(grpA))
for r in grpA:
    how = 'in-table' if r['code'] in tbl else 'mapped->' + r['mapped']
    print('  %s %-10s %s' % (r['code'], how, r['base_comment']))

print('\n=== B 基础技能在表里，只需加别名（零风险）: %d ===' % len(grpB))
for r in grpB:
    print('  %-5s -> %-5s  %-38s 单位数=%d' % (r['code'], r['base'], r['base_comment'], r['units']))

print('\n=== C 基础技能不在表里，需要新增表项: %d ===' % len(grpC))
for r in grpC:
    bases = ','.join(r['bases']) or '?'
    print('  %-5s bases=%-12s %-34s 单位数=%d' % (r['code'], bases, r['base_comment'], r['units']))

print('\n明细 -> camp5_used.json')
