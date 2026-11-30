import json, os, collections
HERE = os.path.dirname(os.path.abspath(__file__))
rows = json.load(open(os.path.join(HERE, 'camp5_used.json'), encoding='utf-8'))
base = {r.get('alias','').strip(): r for r in json.load(open(os.path.join(HERE,'AbilityData.slk.json'),encoding='utf-8')) if r.get('alias')}
table = {t['id']: t for t in json.load(open(os.path.join(HERE,'abilities.json'),encoding='utf-8'))}
mapped = json.load(open(os.path.join(HERE,'camp_custom.json'),encoding='utf-8'))
grpC = [r for r in rows if not (r['code'] in table or r['mapped']) and not r['base_in_table']]
by = collections.defaultdict(list)
for r in grpC:
    by[r['base'] or '?'].append((r['code'], r['units']))
print('bases involved:', len(by), 'total codes:', len(grpC))
row=[]
for b, lst in by.items():
    r = base.get(b, {})
    row.append((len(lst), b, str(r.get('Cool1','-')).strip(), str(r.get('Cost1','-')).strip(),
                str(r.get('Rng1','-')).strip(), (r.get('targs1') or '')[:30],
                (r.get('comments') or '')[:32], ','.join(c for c,_ in lst)[:40]))
row.sort(key=lambda x: (-x[0], x[1]))
print('%-4s %-5s %-6s %-5s %-6s %-30s %-34s %s' % ('n','base','cold','cost','rng','targs','comment','codes'))
for n,b,cd,cost,rng,targs,cmt,codes in row:
    print('%-4d %-5s %-6s %-5s %-6s %-30s %-34s %s' % (n,b,cd,cost,rng,targs,cmt,codes))
