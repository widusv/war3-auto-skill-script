import re

s = open(r'D:\魔兽争霸3\_aicast\Blizzard_patched.j', encoding='latin-1').read()
common = open(r'D:\魔兽争霸3\_aicast\common.j', encoding='latin-1').read()

defpos = {}
for m in re.finditer(r'^function\s+([A-Za-z_]\w*)\s+takes', s, re.M):
    defpos[m.group(1).lower()] = m.start()

natives = set(n.lower() for n in re.findall(r'\bnative\s+([A-Za-z_]\w*)', common))

bad = []
for m in re.finditer(r'\b([A-Za-z_]\w*)\s*\(', s):
    name = m.group(1).lower()
    if name in ('if', 'elseif', 'return', 'call', 'set', 'exitwhen', 'function', 'not', 'and', 'or'):
        continue
    if name in natives:
        continue
    if name not in defpos:
        continue
    if defpos[name] > m.start():
        line = s[:m.start()].count('\n') + 1
        bad.append((line, name))

print('forward references:', len(bad))
for b in bad[:30]:
    print(b)
