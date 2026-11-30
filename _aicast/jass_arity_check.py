"""Rough arity check: count top-level arguments at each call site and compare
against the declared parameter count."""
import re
import sys

SIG = re.compile(r'(?:^|\n)\s*(?:constant\s+)?(?:native|function)\s+([A-Za-z_]\w*)\s+takes\s+(.*?)\s+returns', re.S)
KW = set('''if then else elseif endif loop endloop exitwhen return set call local
and or not function takes returns nothing array native constant globals endglobals type extends'''.split())


def signatures(paths):
    sig = {}
    for p in paths:
        src = open(p, encoding='latin-1').read()
        src = re.sub(r'//[^\n]*', '', src)
        for m in SIG.finditer(src):
            name, params = m.group(1), m.group(2).strip()
            n = 0 if params == 'nothing' else params.count(',') + 1
            sig[name] = n
    return sig


def calls(src):
    out = []
    for m in re.finditer(r'([A-Za-z_]\w*)\s*\(', src):
        name = m.group(1)
        if name in KW:
            continue
        i = m.end() - 1
        depth = 0
        j = i
        n = 0
        empty = True
        while j < len(src):
            c = src[j]
            if c == '(':
                depth += 1
                if depth > 1:
                    empty = False
            elif c == ')':
                depth -= 1
                if depth == 0:
                    break
            elif c == ',' and depth == 1:
                n += 1
                empty = False
            elif depth == 1 and not c.isspace():
                empty = False
            j += 1
        argc = 0 if empty else n + 1
        out.append((name, argc))
    return out


def main(common, patched):
    sig = signatures([common, patched])
    src = open(patched, encoding='latin-1').read()
    src = re.sub(r'//[^\n]*', '', src)
    src = re.sub(r'"[^"\n]*"', '""', src)
    bad = 0
    checked = 0
    for name, argc in calls(src):
        if name not in sig:
            continue
        checked += 1
        if sig[name] != argc:
            bad += 1
            if bad <= 20:
                print('ARITY MISMATCH %s: call has %d, declared %d' % (name, argc, sig[name]))
    print('checked %d calls, %d mismatches' % (checked, bad))
    return bad == 0


if __name__ == '__main__':
    sys.exit(0 if main(sys.argv[1], sys.argv[2]) else 1)
