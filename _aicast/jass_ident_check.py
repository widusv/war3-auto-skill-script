"""Checks that every called name exists in common.j or Blizzard.j, and that all
zzAIC_* identifiers are declared."""
import re
import sys

KW = set('''if then else elseif endif loop endloop exitwhen return set call local
and or not function takes returns nothing array native constant globals endglobals
type extends'''.split())

native_re = re.compile(r'^\s*(?:constant\s+)?native\s+([A-Za-z_]\w*)', re.M)
type_re = re.compile(r'^\s*type\s+([A-Za-z_]\w*)\s+extends', re.M)
const_re = re.compile(r'^\s*constant\s+[A-Za-z_]\w*\s+([A-Za-z_]\w*)\s*=', re.M)
fj_re = re.compile(r'^function\s+([A-Za-z_]\w*)\s+takes', re.M)
gvar_re = re.compile(r'^\s{2,}(?:constant\s+)?[A-Za-z_]\w*\s+(?:array\s+)?([A-Za-z_]\w*)\s*(?:=|$)', re.M)


def names_of(path, include_globals=True):
    src = open(path, encoding='latin-1').read()
    out = set(native_re.findall(src)) | set(type_re.findall(src))
    out |= set(const_re.findall(src))
    if include_globals:
        out |= set(fj_re.findall(src))
        # globals declared between globals/endglobals
        for block in re.findall(r'^globals$(.*?)^endglobals$', src, re.M | re.S):
            for line in block.splitlines():
                m = re.match(r'^\s+(?:constant\s+)?[A-Za-z_]\w*\s+(?:array\s+)?([A-Za-z_]\w*)\s*(?:=|$)', line)
                if m:
                    out.add(m.group(1))
    return out


def main(common, patched):
    known = names_of(common, include_globals=False)
    pj = names_of(patched, include_globals=True)
    known_all = known | pj

    src = open(patched, encoding='latin-1').read()
    # strip comments and strings
    src = re.sub(r'//[^\n]*', '', src)
    src = re.sub(r'"[^"\n]*"', '""', src)

    calls = set(re.findall(r'([A-Za-z_]\w*)\s*\(', src))
    unknown = sorted(c for c in calls if c not in known_all and c not in KW)
    print('calls checked:', len(calls), 'unknown:', len(unknown))
    for u in unknown:
        print('  UNKNOWN CALL:', u)

    # zzAIC identifiers must be declared somewhere (global, function, local, param)
    locals_ = set(re.findall(r'local\s+[A-Za-z_]\w*\s+(?:array\s+)?([A-Za-z_]\w*)', src))
    params = set()
    for sig in re.findall(r'^function\s+\w+\s+takes\s+([^\n]*?)\s+returns', src, re.M):
        if sig.strip() == 'nothing':
            continue
        for part in sig.split(','):
            toks = part.split()
            if len(toks) >= 2:
                params.add(toks[-1])
    # every UPPER_CASE constant must exist in common.j or Blizzard.j
    consts = set(re.findall(r'\b([A-Z][A-Z0-9_]*_[A-Z0-9_]+)\b', open(common, encoding='latin-1').read()))
    used_consts = set(re.findall(r'\b([A-Z][A-Z0-9_]*_[A-Z0-9_]+)\b', src))
    missing_consts = sorted(c for c in used_consts if c not in consts and c not in KW)
    print('constants used:', len(used_consts), 'missing:', len(missing_consts))
    for c in missing_consts[:20]:
        print('  MISSING CONST:', c)

    used = set(re.findall(r'\b(zzAIC_\w+)', src))
    declared = known_all | locals_ | params
    und = sorted(u for u in used if u not in declared)
    print('zzAIC identifiers used:', len(used), 'undeclared:', len(und))
    for u in und:
        print('  UNDECLARED:', u)
    return not unknown and not und and not missing_consts


if __name__ == '__main__':
    ok = main(sys.argv[1], sys.argv[2])
    sys.exit(0 if ok else 1)
