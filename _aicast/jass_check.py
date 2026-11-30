"""Rough JASS structure checker: strips comments/strings, then balances blocks.

Handles `function` used as a function pointer (followed by a name but not `takes`).
"""
import re
import sys

TOKEN = re.compile(r"[A-Za-z_][A-Za-z0-9_]*|[0-9]+\.[0-9]+|[0-9]+|\S")


def strip(src):
    out = []
    i = 0
    n = len(src)
    while i < n:
        c = src[i]
        if c == '/' and i + 1 < n and src[i + 1] == '/':
            while i < n and src[i] != '\n':
                i += 1
        elif c == '"':
            i += 1
            while i < n and src[i] != '"':
                i += 1
            i += 1
            out.append(' "S" ')
        elif c == "'" and i + 5 < n and src[i + 5] == "'":
            out.append(" 'ID' ")
            i += 6
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def check(path):
    src = open(path, encoding='latin-1').read()
    toks = TOKEN.findall(strip(src))
    stack = []
    errors = []
    for idx, t in enumerate(toks):
        nxt = toks[idx + 2] if idx + 2 < len(toks) else ''
        if t == 'globals':
            stack.append('globals')
        elif t == 'function':
            if nxt == 'takes':
                stack.append('function')
        elif t == 'endfunction':
            if not stack or stack[-1] != 'function':
                errors.append((idx, 'endfunction without function'))
            else:
                stack.pop()
        elif t == 'endglobals':
            if not stack or stack[-1] != 'globals':
                errors.append((idx, 'endglobals without globals'))
            else:
                stack.pop()
        elif t == 'if':
            stack.append('if')
        elif t == 'endif':
            if not stack or stack[-1] != 'if':
                errors.append((idx, 'endif without if (top=%s)' % (stack[-1] if stack else 'none')))
            else:
                stack.pop()
        elif t == 'loop':
            stack.append('loop')
        elif t == 'endloop':
            if not stack or stack[-1] != 'loop':
                errors.append((idx, 'endloop without loop (top=%s)' % (stack[-1] if stack else 'none')))
            else:
                stack.pop()
    print(path)
    print('  tokens:', len(toks), 'open blocks left:', stack[:10])
    if errors:
        for e in errors[:10]:
            print('  ERROR', e)
    else:
        print('  structure OK')
    return len(stack) == 0 and not errors


if __name__ == '__main__':
    ok = True
    for p in sys.argv[1:]:
        ok = check(p) and ok
    sys.exit(0 if ok else 1)
