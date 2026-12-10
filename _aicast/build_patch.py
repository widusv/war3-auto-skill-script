import json

WORK = r'D:\魔兽争霸3\_aicast'

rows = json.load(open(WORK + r'\AbilityData.slk.json', encoding='utf-8'))
by = {r.get('alias', '').strip(): r for r in rows if r.get('alias')}

# 表内冷却下限：低于它的技能用这个值记冷却，避免引擎每 3 秒重试
CD_MIN = {
    'ACfn': 8.0, 'ACpa': 5.0, 'ACsl': 6.0, 'Acht': 12.0, 'Aphx': 90.0,
    'Absk': 30.0, 'Afzy': 30.0, 'ANss': 40.0, 'ACmf': 10.0, 'Alsh': 3.0,
    'Atau': 15.0, 'AUds': 90.0,
}

# base alias, order, kind(0 target/1 point/2 immediate), role, priority,
# no-friendly-fire, min target hp, needs target mana, min target level, explicit order id
SPEC = [
    ('Awfb', 'firebolt', 0, 0, 80, 0, 0.0, 0, 3, 0),
    ('ACbc', 'breathoffire', 1, 1, 50, 0, 0.0, 0, 0, 0),
    ('ANht', 'howlofterror', 2, 8, 65, 0, 0.0, 0, 0, 852588),
    ('Ahea', 'heal', 0, 2, 95, 0, 0.0, 0, 0, 0),
    ('Anh1', 'heal', 0, 2, 95, 0, 0.0, 0, 0, 0),
    ('AOhw', 'healingwave', 0, 2, 95, 0, 0.0, 0, 0, 0),
    ('Arej', 'rejuvenation', 0, 2, 95, 0, 0.0, 0, 0, 852160),
    ('AHtc', 'thunderclap', 2, 5, 90, 0, 0.0, 0, 0, 0),
    ('AOws', 'stomp', 2, 5, 90, 0, 0.0, 0, 0, 0),
    ('AEfk', 'fanofknives', 2, 5, 90, 0, 0.0, 0, 0, 0),
    ('AUfn', 'frostnova', 0, 0, 85, 0, 0.0, 0, 0, 0),
    ('Aroa', 'roar', 2, 9, 85, 0, 0.0, 0, 0, 0),
    ('ANta', 'taunt', 2, 5, 85, 0, 0.0, 0, 0, 0),
    ('AHtb', 'thunderbolt', 0, 0, 80, 0, 0.0, 0, 0, 0),
    ('AOcl', 'chainlightning', 0, 0, 80, 0, 0.0, 0, 0, 0),
    ('AUdc', 'deathcoil', 0, 0, 80, 0, 0.0, 0, 0, 0),
    ('AEmb', 'manaburn', 0, 0, 80, 0, 0.0, 1, 0, 0),
    ('Afod', 'fingerofdeath', 0, 0, 75, 0, 400.0, 0, 0, 852230),
    ('Aslo', 'slow', 0, 4, 75, 0, 0.0, 0, 0, 0),
    ('Acrs', 'curse', 0, 4, 75, 0, 0.0, 0, 0, 0),
    ('Afa2', 'faeriefire', 0, 4, 75, 0, 0.0, 0, 0, 0),
    ('Aens', 'ensnare', 0, 4, 75, 0, 0.0, 0, 0, 0),
    ('Apg2', 'purge', 0, 4, 75, 0, 0.0, 0, 0, 0),
    ('AOhx', 'hex', 0, 4, 70, 0, 0.0, 0, 0, 0),
    ('AUsl', 'sleep', 0, 4, 45, 0, 1100.0, 0, 6, 0),
    ('Aply', 'polymorph', 0, 4, 65, 0, 500.0, 0, 3, 0),
    ('Acri', 'cripple', 0, 4, 65, 0, 0.0, 0, 4, 0),
    ('Acyc', 'cyclone', 0, 4, 65, 0, 500.0, 0, 0, 0),
    ('Aams', 'antimagicshell', 0, 3, 60, 0, 0.0, 0, 0, 852186),
    ('Auhf', 'unholyfrenzy', 0, 3, 60, 0, 0.0, 0, 0, 0),
    ('Apos', 'possession', 0, 7, 70, 0, 0.0, 0, 0, 0),
    ('Ainf', 'innerfire', 0, 3, 60, 0, 0.0, 0, 0, 0),
    ('Ablo', 'bloodlust', 0, 3, 60, 0, 0.0, 0, 0, 0),
    ('Aivs', 'invisibility', 0, 3, 60, 0, 0.0, 0, 0, 0),
    ('Aspl', 'spiritlink', 0, 3, 60, 0, 0.0, 0, 0, 0),
    # Keep old table slots stable. The AUfu family has native autocast.
    ('ACf2', 'frostarmor', 0, 10, 60, 0, 0.0, 0, 0, 0),
    ('ACfa', 'frostarmor', 0, 3, 0, 0, 0.0, 0, 0, 0),
    ('Advm', 'devourmagic', 1, 1, 55, 0, 0.0, 0, 0, 852536),
    ('Aclf', 'cloud', 1, 1, 60, 0, 0.0, 0, 0, 852473),
    ('Asta', 'stasistrap', 1, 1, 60, 0, 0.0, 0, 0, 852114),
    ('Aast', 'ancestralspirit', 0, 0, 45, 0, 0.0, 0, 0, 852490),
    ('Adcn', 'disenchant', 1, 1, 70, 0, 0.0, 0, 0, 852057),
    ('Amls', 'aerialshackles', 0, 0, 70, 0, 0.0, 0, 0, 852480),
    ('AUim', 'impale', 1, 1, 50, 0, 0.0, 0, 0, 0),
    ('AUcs', 'carrionswarm', 1, 1, 50, 0, 0.0, 0, 0, 0),
    ('AHfs', 'flamestrike', 1, 1, 50, 2, 0.0, 0, 0, 0),
    ('AHbz', 'blizzard', 1, 1, 50, 2, 0.0, 0, 0, 0),
    ('AOsh', 'shockwave', 1, 1, 50, 0, 0.0, 0, 0, 0),
    ('ACrf', 'rainoffire', 1, 1, 40, 1, 0.0, 0, 0, 0),
    ('AHwe', 'waterelemental', 2, 6, 40, 0, 0.0, 0, 0, 0),
    ('AOsw', 'ward', 1, 6, 40, 0, 0.0, 0, 0, 0),
    ('ACtb', 'thunderbolt', 0, 0, 80, 0, 0.0, 0, 0, 852252),
    ('ACtc', 'thunderclap', 2, 5, 90, 0, 0.0, 0, 0, 852253),
    ('Aenr', 'entanglingroots', 0, 4, 70, 0, 0.0, 0, 0, 0),
    ('Aenw', 'entanglingroots', 0, 4, 70, 0, 0.0, 0, 0, 0),
    ('ACss', 'shadowstrike', 0, 4, 70, 0, 0.0, 0, 3, 0),
    ('Ache', 'chaindispel', 0, 4, 65, 0, 0.0, 0, 0, 852615),
    ('ACch', 'charm', 0, 7, 60, 0, 0.0, 0, 0, 852581),
    ('ACfl', 'forkedlightning', 0, 0, 80, 0, 0.0, 0, 0, 0),
    ('ACmo', 'monsoon', 1, 1, 50, 0, 0.0, 0, 0, 0),
    ('ACbf', 'breathoffrost', 1, 1, 50, 0, 0.0, 0, 0, 0),
    ('ACds', 'divineshield', 2, 6, 70, 0, 0.0, 0, 0, 0),
    ('ANwk', 'windwalk', 2, 6, 60, 0, 0.0, 0, 0, 0),
    ('ACim', 'immolation', 2, 6, 60, 0, 0.0, 0, 0, 0),
    ('AChv', 'healingwave', 0, 2, 95, 0, 0.0, 0, 0, 0),
    ('ACcl', 'chainlightning', 0, 0, 80, 0, 0.0, 0, 0, 0),
    ('ACsi', 'silence', 1, 1, 60, 0, 0.0, 0, 0, 0),
    ('Ahwd', 'healingward', 1, 6, 40, 0, 0.0, 0, 0, 0),
    ('AOsf', 'spiritwolf', 2, 6, 40, 0, 0.0, 0, 0, 0),
    ('AEfn', 'forceofnature', 1, 10, 40, 0, 0.0, 0, 0, 0),
    ('ACad', 'animatedead', 2, 6, 40, 0, 0.0, 0, 0, 0),
]


def fnum(s, default=0.0):
    try:
        return float(s)
    except Exception:
        return default


def decision_area(row, order):
    # Stasis Trap stores its trigger radius in DataB, not the usual Area.
    return fnum(row.get('DataB1' if order == 'stasistrap' else 'Area1'))


entries = []
seen_codes = set()
for base, order, kind, role, prio, noff, minhp, needmana, minlevel, oid in SPEC:
    r0 = by.get(base)
    if not r0:
        print('WARN base missing', base)
        continue
    code = (r0.get('code') or base).strip()
    if code in seen_codes:
        continue
    seen_codes.add(code)
    variants = [r for r in rows if (r.get('code') or '').strip() == code and r.get('alias')]
    variants.sort(key=lambda r: 0 if r.get('alias') == base else 1)
    for r in variants[:6]:
        aid = r.get('alias', '').strip()
        if not aid:
            continue
        targs = r.get('targs1', '') or ''
        raw = (r.get('BuffID1', '') or '').strip().split(',')
        buffs = [x.strip() for x in raw if x.strip()]
        if order == "frostarmor":
            buffs = buffs[:1]  # BUfa is armor; Bfro is the slow on the attacker.
        if role == 2 and order != "rejuvenation":
            buffs = []
        while len(buffs) < 3:
            buffs.append('')
        entries.append((prio, aid, order, kind, role, fnum(r.get('Rng1')), decision_area(r, order),
                        max(fnum(r.get('Cool1')), CD_MIN.get(code, 0.0)), int(fnum(r.get('Cost1'))),
                        1 if 'self' in targs.split(',') else 0, 1 if 'nonhero' in targs else 0,
                        buffs[0], buffs[1], buffs[2], noff, minhp, needmana, minlevel, oid))

# ---- campaign custom abilities (auto-mapped) ----
import os

CAMP_FILE = WORK + r'\camp_custom.json'

# base ability -> (order string, kind, role, priority, noFF, minHp, order id)
# only bases whose order string we are confident about; others are skipped
EXTRA = {
    'ACbc': ('breathoffire', 1, 1, 50, 0, 0.0, 0),
    'ACfl': ('forkedlightning', 0, 0, 80, 0, 0.0, 0),
    'ACim': ('immolation', 2, 6, 30, 0, 0.0, 0),
    'ACss': ('shadowstrike', 0, 4, 75, 0, 0.0, 0),
    'ACt2': ('thunderclap', 2, 5, 85, 0, 0.0, 0),
    'ACds': ('divineshield', 2, 6, 40, 0, 0.0, 0),
    'AHhb': ('holybolt', 0, 2, 90, 0, 0.0, 0),
    'ANab': ('acidbomb', 0, 4, 75, 0, 0.0, 0),
    'ANcs': ('clusterrockets', 1, 1, 50, 0, 0.0, 0),
    'ANfl': ('forkedlightning', 0, 0, 80, 0, 0.0, 0),
    'ANsi': ('silence', 1, 1, 60, 0, 0.0, 0),
    'ANso': ('soulburn', 0, 4, 70, 0, 0.0, 0),
    'ANr3': ('rainofchaos', 1, 1, 40, 0, 0.0, 0),
    # --- 2026-11-28 新收：order 全部经 Game.dll 字串校验 ---
    'ACfn': ('frostnova', 0, 0, 84, 1, 0.0, 0),
    'ACpa': ('parasite', 0, 0, 62, 0, 300.0, 0),
    'ACsl': ('sleep', 0, 4, 70, 0, 700.0, 0),
    'Acht': ('howlofterror', 2, 8, 65, 0, 0.0, 0),
    'Absk': ('berserk', 2, 6, 40, 0, 0.0, 0),
    'Afzy': ('frenzy', 0, 3, 60, 0, 0.0, 0),
    'ANss': ('spellshield', 2, 10, 45, 0, 0.0, 0),
    'Alsh': ('lightningshield', 0, 3, 55, 0, 0.0, 0),
    'Atau': ('taunt', 2, 5, 72, 0, 0.0, 0),
    'AUds': ('darksummoning', 1, 10, 25, 0, 0.0, 0),
    'AOwk': ('windwalk', 2, 6, 30, 0, 0.0, 0),
    'Acmg': ('controlmagic', 0, 0, 40, 0, 0.0, 0),
    'Awfb': ('firebolt', 0, 0, 80, 0, 0.0, 0),
    'ACcl': ('chainlightning', 0, 0, 80, 0, 0.0, 0),
    'AChv': ('healingwave', 0, 2, 95, 0, 0.0, 0),
    'ACtb': ('thunderbolt', 0, 0, 80, 0, 0.0, 0),
    'ACsi': ('silence', 1, 1, 60, 0, 0.0, 0),
    'ANrf': ('rainoffire', 1, 1, 40, 1, 0.0, 0),
    'Awrs': ('stomp', 2, 5, 90, 0, 0.0, 852127),
    'ACs9': ('spiritwolf', 2, 6, 40, 0, 0.0, 852126),
    'ACsf': ('spiritwolf', 2, 6, 40, 0, 0.0, 852126),
    'Arsw': ('ward', 1, 6, 40, 0, 0.0, 852504),
    'ANsb': ('thunderbolt', 0, 0, 80, 0, 0.0, 0),
    'ACde': ('devourmagic', 1, 1, 55, 0, 0.0, 852536),
    'AUls': ('locustswarm', 2, 6, 40, 0, 0.0, 0),
    'AHbn': ('banish', 0, 4, 65, 0, 0.0, 0),
}

spec_map = {}
for base, order, kind, role, prio, noff, minhp, needmana, minlevel, oid in SPEC:
    spec_map[base] = (order, kind, role, prio, noff, minhp, needmana, minlevel, oid)

camp_added = 0
camp_skipped = 0
if os.path.exists(CAMP_FILE):
    camp = json.load(open(CAMP_FILE, encoding='utf-8'))
    have_ids = set(e[1] for e in entries)
    for cid, base in camp.items():
        if cid in have_ids:
            continue
        r0 = by.get(base)
        if not r0:
            camp_skipped += 1
            continue
        cfg = spec_map.get(base)
        if not cfg:
            e = EXTRA.get(base)
            if e:
                cfg = (e[0], e[1], e[2], e[3], e[4], e[5], 0, 0, e[6])
        if not cfg:
            camp_skipped += 1
            continue
        order, kind, role, prio, noff, minhp, needmana, minlevel, oid = cfg
        if role == 3:
            if int(fnum(r0.get('Cost1'))) > 100:
                if minlevel < 5:
                    minlevel = 5
            elif int(fnum(r0.get('Cost1'))) > 50:
                if minlevel < 3:
                    minlevel = 3
        if role == 4:
            if int(fnum(r0.get('Cost1'))) > 100:
                if minlevel < 4:
                    minlevel = 4
            elif int(fnum(r0.get('Cost1'))) > 50:
                if minlevel < 3:
                    minlevel = 3
        if base == 'AHfs':
            noff = 0
        if base in ('Awfb', 'ANfl', 'ACfl', 'ANsb', 'ANso'):
            if minlevel < 3:
                minlevel = 3
        targs = r0.get('targs1', '') or ''
        raw = (r0.get('BuffID1', '') or '').strip().split(',')
        buffs = [x.strip() for x in raw if x.strip()]
        if order == "frostarmor":
            buffs = buffs[:1]  # BUfa is armor; Bfro is the slow on the attacker.
        if role == 2 and order != "rejuvenation":
            buffs = []
        while len(buffs) < 3:
            buffs.append('')
        # Erathia campaign war3campaign.w3a: A60Q overrides ANso acdn level 1 to 20.
        cooldown = 20.0 if (cid, base) == ('A60Q', 'ANso') else fnum(r0.get('Cool1'))
        entries.append((prio - 20, cid, order, kind, role, fnum(r0.get('Rng1')), decision_area(r0, order),
                        max(cooldown, CD_MIN.get(base, 0.0)), int(fnum(r0.get('Cost1'))),
                        1 if 'self' in targs.split(',') else 0, 1 if 'nonhero' in targs else 0,
                        buffs[0], buffs[1], buffs[2], noff, minhp, needmana, minlevel, oid))
        have_ids.add(cid)
        camp_added += 1
print('campaign entries added:', camp_added, 'skipped:', camp_skipped)

SUMMON_BY_ALIAS = {}
for _r in rows:
    _a = (_r.get('alias') or '').strip()
    _u = (_r.get('UnitID1') or '').strip()
    if len(_u) != 4:
        # 多级召唤把单位 ID 放在 UnitID2/3/4
        for _k in ('UnitID2', 'UnitID3', 'UnitID4'):
            _v = (_r.get(_k) or '').strip()
            if len(_v) == 4:
                _u = _v
                break
    if _a and len(_u) == 4:
        SUMMON_BY_ALIAS[_a] = _u

ENTRY_SUMMON = {}
try:
    _camp_map = camp
except NameError:
    _camp_map = {}
for _e in entries:
    _aid = _e[1]
    _sid = SUMMON_BY_ALIAS.get(_aid)
    if not _sid:
        _b = _camp_map.get(_aid)
        if _b:
            _sid = SUMMON_BY_ALIAS.get(_b)
    if _sid:
        ENTRY_SUMMON[_aid] = _sid

GROUNDONLY_IDS = set()
for _r in rows:
    _t = (_r.get('targs1') or '')
    if ('ground' in _t) and ('air' not in _t):
        _a = (_r.get('alias') or '').strip()
        if _a:
            GROUNDONLY_IDS.add(_a)

ENTRY_GROUNDONLY = set()
try:
    _cg = camp
except NameError:
    _cg = {}
for _e in entries:
    _aid = _e[1]
    if _aid in GROUNDONLY_IDS:
        ENTRY_GROUNDONLY.add(_aid)
    elif _cg.get(_aid) in GROUNDONLY_IDS:
        ENTRY_GROUNDONLY.add(_aid)

NOSTRUCT_IDS = set()
try:
    for _cid, _base in camp.items():
        if _base == 'AHfs':
            NOSTRUCT_IDS.add(_cid)
except NameError:
    pass
AUTOCAST_ORDERS = {'heal', 'innerfire', 'slow', 'curse', 'faeriefire', 'bloodlust', 'raisedead',
                   'frenzy', 'parasite'}
_before = len(entries)
entries = [e for e in entries if e[2] not in AUTOCAST_ORDERS]
print('autocast entries removed:', _before - len(entries))

# Keep the catalog slots and target metadata intact; Sleep is player-controlled.
entries = [(*e[:4], 10, *e[5:]) if e[2] == 'sleep' else e for e in entries]
entries.sort(key=lambda e: -e[0])

lines = []
for idx, e in enumerate(entries):
    (prio, aid, order, kind, role, rng, area, cd, cost, selfok, nohero, buff, buff2, buff3,
     noff, minhp, needmana, minlevel, oid) = e
    lines.append("    set zzAIC_AbilId[%d] = '%s'" % (idx, aid))
    lines.append('    set zzAIC_AbilOrder[%d] = "%s"' % (idx, order))
    lines.append('    set zzAIC_AbilKind[%d] = %d' % (idx, kind))
    lines.append('    set zzAIC_AbilRole[%d] = %d' % (idx, role))
    lines.append('    set zzAIC_AbilRange[%d] = %.1f' % (idx, rng))
    lines.append('    set zzAIC_AbilArea[%d] = %.1f' % (idx, area))
    lines.append('    set zzAIC_AbilCd[%d] = %.1f' % (idx, cd))
    lines.append('    set zzAIC_AbilCost[%d] = %d' % (idx, cost))
    lines.append('    set zzAIC_AbilSelf[%d] = %d' % (idx, selfok))
    lines.append('    set zzAIC_AbilNoHero[%d] = %d' % (idx, nohero))
    lines.append('    set zzAIC_AbilNoFF[%d] = %d' % (idx, noff))
    lines.append('    set zzAIC_AbilMinHp[%d] = %.1f' % (idx, minhp))
    lines.append('    set zzAIC_AbilNeedMana[%d] = %d' % (idx, needmana))
    lines.append('    set zzAIC_AbilMinLevel[%d] = %d' % (idx, minlevel))
    lines.append('    set zzAIC_AbilOid[%d] = %d' % (idx, oid))

    if needmana:
        row = by.get(aid) or by[_camp_map[aid]]
        cap = 0.0
        for level in range(3):
            cap = fnum(row.get('DataA%d' % (level + 1)), cap)
            assert cap > 0, aid
            lines.append('    set zzAIC_BurnCap[%d] = %.1f' % (3 * idx + level, cap))

    if aid in ENTRY_GROUNDONLY:
        lines.append('    set zzAIC_AbilGroundOnly[%d] = 1' % idx)

    if aid in ENTRY_SUMMON:
        lines.append("    set zzAIC_AbilSummon[%d] = '%s'" % (idx, ENTRY_SUMMON[aid]))

    if aid in NOSTRUCT_IDS:
        lines.append('    set zzAIC_AbilNoStruct[%d] = 1' % idx)
    if buff:
        lines.append("    set zzAIC_AbilBuff[%d] = '%s'" % (idx, buff))
    else:
        lines.append('    set zzAIC_AbilBuff[%d] = 0' % idx)
    if buff2:
        lines.append("    set zzAIC_AbilBuff2[%d] = '%s'" % (idx, buff2))
    else:
        lines.append('    set zzAIC_AbilBuff2[%d] = 0' % idx)
    if buff3:
        lines.append("    set zzAIC_AbilBuff3[%d] = '%s'" % (idx, buff3))
    else:
        lines.append('    set zzAIC_AbilBuff3[%d] = 0' % idx)

table = '\n'.join(lines) + '\n    set zzAIC_AbilCount = %d' % len(entries)
print('table entries:', len(entries))
print('order:', ' '.join(e[1] for e in entries[:14]))
print('oid:', ' '.join('%s:%d' % (e[1], e[18]) for e in entries if e[18] != 0))
print('minHp:', ' '.join('%s:%d' % (e[1], e[15]) for e in entries if e[15] > 0))
print('minLevel:', ' '.join('%s:%d' % (e[1], e[17]) for e in entries if e[17] > 0))

# online toolkit: same table, machine readable (external tool must not re-derive it)
_kit = []
for _idx, _e in enumerate(entries):
    (_p, _aid, _order, _kind, _role, _rng, _area, _cd, _cost, _selfok, _nohero, _b1, _b2, _b3,
     _noff, _minhp, _needmana, _minlevel, _oid) = _e
    _kit.append({'i': _idx, 'id': _aid, 'order': _order, 'kind': _kind, 'role': _role,
                 'range': _rng, 'area': _area, 'cd': _cd, 'cost': _cost, 'self': _selfok,
                 'nohero': _nohero, 'noff': _noff, 'minhp': _minhp, 'needmana': _needmana,
                 'minlevel': _minlevel, 'oid': _oid, 'buff': _b1, 'buff2': _b2, 'buff3': _b3})
open(WORK + r'\abilities.json', 'w', encoding='utf-8', newline='\n').write(
    json.dumps(_kit, ensure_ascii=False, indent=1))
print('abilities.json:', len(_kit))

globals_txt = open(WORK + r'\zz_globals.j', encoding='utf-8').read()
lib = open(WORK + r'\zz_lib.j', encoding='utf-8').read()
lib = lib.replace('//__TABLE__', table)

src = open(WORK + r'\Blizzard_War3Patch.mpq.j', encoding='latin-1').read()
gi = src.index('\nglobals\n') + len('\nglobals\n')
src = src[:gi] + globals_txt + src[gi:]
marker = 'function InitBlizzard takes nothing returns nothing'
pos = src.index(marker)
src = src[:pos] + lib + '\n' + src[pos:]
old = '    call DetectGameStarted()\nendfunction'
assert src.count(old) == 1
src = src.replace(old, '    call DetectGameStarted()\n    call zzAIC_Init()\nendfunction', 1)
open(WORK + r'\Blizzard_patched.j', 'w', encoding='latin-1', newline='\n').write(src)
print('lines:', src.count('\n'), 'size:', len(src))
