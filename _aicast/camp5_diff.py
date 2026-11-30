# -*- coding: utf-8 -*-
import json
import os
import re
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mpq_patch import Archive

HERE = os.path.dirname(os.path.abspath(__file__))
old, _ = Archive(os.path.join(r'D:\魔兽争霸3\Warcraft III', 'War3Patch.mpq')).read(r'Scripts\Blizzard.j')
old = old.decode('latin-1')
new = open(os.path.join(HERE, 'Blizzard_patched.j'), encoding='latin-1').read()

def ids(src):
    rows = re.findall(r"set zzAIC_AbilId\[(\d+)\] = '(.{4})'", src)
    return {a: int(i) for i, a in rows}, {int(i): a for i, a in rows}

o, _ = ids(old)
n, order_new = ids(new)
added = [a for a in n if a not in o]
print('旧 %d 条 / 新 %d 条 / 新增 %d 条' % (len(o), len(n), len(added)))

tbl = {t['id']: t for t in json.load(open(os.path.join(HERE, 'abilities.json'), encoding='utf-8'))}
base = {r.get('alias', '').strip(): r for r in
        json.load(open(os.path.join(HERE, 'AbilityData.slk.json'), encoding='utf-8')) if r.get('alias')}
camp = json.load(open(os.path.join(HERE, 'camp_custom.json'), encoding='utf-8'))

rows = []
for a in added:
    t = tbl.get(a, {})
    b = camp.get(a, '')
    meta = base.get(b, base.get(a, {}))
    rows.append((a, b or '-', t.get('order', ''), t.get('role'), t.get('kind'),
                 t.get('cd'), t.get('cost'), (meta.get('comments') or '')[:34]))
rows.sort(key=lambda x: (x[1], x[0]))
print('%-6s %-6s %-18s %-4s %-4s %-6s %-5s %s' % ('ID', '基础', 'order', 'role', 'kind', 'cd', 'cost', '技能'))
for r in rows:
    print('%-6s %-6s %-18s %-4s %-4s %-6s %-5s %s' % r)
