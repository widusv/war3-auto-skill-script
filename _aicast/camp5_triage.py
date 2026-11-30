# -*- coding: utf-8 -*-
r"""camp5_triage.py - 把 camp5_used.json 里的自定义技能按基础技能归类,
给出"能否施放 / 该用什么释放机制"的初判。
"""
import json
import os
import collections

HERE = os.path.dirname(os.path.abspath(__file__))
rows = json.load(open(os.path.join(HERE, 'camp5_used.json'), encoding='utf-8'))
base = {r.get('alias', '').strip(): r for r in
        json.load(open(os.path.join(HERE, 'AbilityData.slk.json'), encoding='utf-8'))
        if r.get('alias')}
table = {t['id']: t for t in json.load(open(os.path.join(HERE, 'abilities.json'), encoding='utf-8'))}
mapped = json.load(open(os.path.join(HERE, 'camp_custom.json'), encoding='utf-8'))


def info(b):
    r = base.get(b, {})
    return {
        'cast': str(r.get('Cast1', '')).strip(),
        'targs': (r.get('targs1') or '')[:28],
        'rng': str(r.get('Rng1', '')).strip(),
        'cd': str(r.get('Cool1', '')).strip(),
        'cost': str(r.get('Cost1', '')).strip(),
        'area': str(r.get('Area1', '')).strip(),
        'cmt': (r.get('comments') or '')[:34],
    }


grpB = [r for r in rows if not (r['code'] in table or r['mapped']) and r['base_in_table']]
grpC = [r for r in rows if not (r['code'] in table or r['mapped']) and not r['base_in_table']]

print('=== B: %d 条，基础技能已在表中（加别名即可）===' % len(grpB))
byb = collections.defaultdict(list)
for r in grpB:
    byb[r['base']].append(r['code'])
for b in sorted(byb, key=lambda x: -len(byb[x])):
    t = table[b]
    print('  %-5s role=%d kind=%d cd=%-5s cost=%-4s rng=%-6s  %-30s <- %s' % (
        b, t['role'], t['kind'], t['cd'], t['cost'], t['range'], info(b)['cmt'], ','.join(byb[b])))

print('\n=== C: %d 条，基础技能不在表中 ===' % len(grpC))
passive, active, channel = [], [], []
for r in grpC:
    b = r['base'] or '?'
    i = info(b)
    if b == 'ANcl' or str(i['cast']) in ('0', '-', ''):
        if b == 'ANcl':
            channel.append(r)
        else:
            passive.append(r)
    else:
        active.append(r)

def dump(title, lst, show_fields=False):
    print('\n--- %s: %d 条 ---' % (title, len(lst)))
    by = collections.defaultdict(list)
    for r in lst:
        by[r['base'] or '?'].append((r['code'], r['units']))
    for b in sorted(by, key=lambda x: -len(by[x])):
        i = info(b)
        codes = ','.join(c for c, _ in by[b])
        u = sum(n for _, n in by[b])
        if show_fields:
            print('  %-5s %-34s cast=%-2s cd=%-5s cost=%-4s rng=%-5s targs=%-22s <- %s (单位次%d)' % (
                b, i['cmt'], i['cast'], i['cd'], i['cost'], i['rng'], i['targs'], codes[:46], u))
        else:
            print('  %-5s %-34s <- %s' % (b, i['cmt'], codes[:60]))

dump('C1 可施放（需要定 role/kind）', active, True)
dump('C2 被动/光环/攻击附加（不该进表）', passive)
dump('C3 通道占位 ANcl（地图自写效果，风险高）', channel)
