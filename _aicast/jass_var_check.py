import re
import sys

path = r'D:\魔兽争霸3\_aicast\Blizzard_patched.j'
s = open(path, encoding='latin-1').read()

# declared globals
m = re.search(r'\bglobals\b(.*?)\bendglobals\b', s, re.S)
gb = m.group(1)
globals_decl = set(n.lower() for n in re.findall(r'^\s+(?:constant\s+)?[A-Za-z_]\w*\s+(?:array\s+)?([A-Za-z_]\w*)\s*(?:=|$)', gb, re.M))
# natives + constants from common.j
common = open(r'D:\魔兽争霸3\_aicast\common.j', encoding='latin-1').read()
natives = set(n.lower() for n in re.findall(r'\bnative\s+([A-Za-z_]\w*)', common))
consts = set(n.lower() for n in re.findall(r'\bconstant\s+[A-Za-z_]\w*\s+([A-Za-z_]\w*)', common))
types = set(['unit', 'integer', 'real', 'boolean', 'string', 'player', 'group', 'trigger',
             'timer', 'hashtable', 'boolexpr', 'widget', 'location', 'rect', 'region',
             'sound', 'effect', 'item', 'destructable', 'ability', 'force', 'quest', 'nothing'])

# per-function locals
funcs = {}
cur = None
for line in s.splitlines():
    fm = re.match(r'function\s+([A-Za-z_]\w*)\s+takes', line)
    if fm:
        cur = fm.group(1).lower()
        funcs[cur] = set()
        continue
    if line.strip() == 'endfunction':
        cur = None
        continue
    if cur:
        lm = re.match(r'\s*local\s+[A-Za-z_]\w*\s+(?:array\s+)?([A-Za-z_]\w*)', line)
        if lm:
            funcs[cur].add(lm.group(1).lower())
        pm = re.match(r'function\s+([A-Za-z_]\w*)\s+takes\s+(.*?)\s+returns', line)
        if pm:
            for part in pm.group(2).split(','):
                toks = part.strip().split()
                if len(toks) >= 2:
                    funcs[cur].add(toks[1].lower())

allfuncs = set(funcs)
unknown = []
seen = set()
cur = None
for i, line in enumerate(s.splitlines(), 1):
    fm = re.match(r'function\s+([A-Za-z_]\w*)\s+takes', line)
    if fm:
        cur = fm.group(1).lower()
    if line.strip() == 'endfunction':
        cur = None
    code = re.sub(r'//.*', '', line)
    code = re.sub(r'"[^"]*"', '""', code)
    for tok in re.findall(r'\b[A-Za-z_]\w*\b', code):
        low = tok.lower()
        if not low.startswith('zzai'):
            continue
        scopes = globals_decl | allfuncs | natives | consts | types
        if cur:
            scopes = scopes | funcs[cur]
        if low not in scopes:
            key = (cur, low)
            if key not in seen:
                seen.add(key)
                unknown.append((i, cur, tok, line.strip()))

print('unknown zzAIC identifiers:', len(unknown))
for u in unknown[:25]:
    print(u)
