"""Wall-clock decision soak. Run from the checkout after building the patch and map.

Uses the generated JASS and actual map/SLK constants. The spatial mocks operate
on unit centers. No simulated damage, AI victory, native FPS or hit results.
"""
import argparse
from collections import Counter
from datetime import datetime
import hashlib
import json
from pathlib import Path
import random
import struct
import time

from mpq_patch import Archive
from test_runtime import Unit, catalog_scenario, data, decide, reset_case, root, save


def check_objects(map_path, rows):
    archive = Archive(map_path)
    objects = archive.read('war3map.w3a')[0]
    pos = 4
    changes = {}
    for _ in range(2):
        count, = struct.unpack_from('<I', objects, pos)
        pos += 4
        for _ in range(count):
            base, custom, count_fields = struct.unpack_from('<4s4sI', objects, pos)
            pos += 12
            fields = changes.setdefault((custom if any(custom) else base).decode(), {})
            for _ in range(count_fields):
                name, kind, level, column = struct.unpack_from('<4sIII', objects, pos)
                pos += 16
                if kind == 3:
                    end = objects.index(0, pos)
                    value = objects[pos:end].decode()
                    pos = end + 1
                else:
                    value, = struct.unpack_from('<i' if kind == 0 else '<f', objects, pos)
                    pos += 4
                fields[name.decode(), level] = value
                pos += 4
    assert pos == len(objects)
    base_rows = {r['alias']: r for r in json.loads((root/'AbilityData.slk.json').read_text('utf8'))}
    for aid in ('ACbc', 'ACde', 'Advm', 'A60Q', 'Adsm', 'Ambb'):
        fields = changes.get(aid, {})
        base = base_rows['ANso' if aid == 'A60Q' else aid]
        for key, field, slk in [('range','aran','Rng1'), ('cd','acdn','Cool1'), ('cost','amcs','Cost1'), ('area','aare','Area1')]:
            if aid == 'Ambb' and key == 'area':  # MBUR is a single-target spell.
                continue
            expected = fields.get((field, 1), 0.0 if base[slk] == '-' else float(base[slk]))
            assert rows[aid][key] == expected, (aid, key, rows[aid][key], expected)
    assert changes['A60Q']['acdn', 1] == 20.


def breath(sim, row, rng, totals):
    caster = reset_case(sim, row)
    caster.x, caster.y = rng.randint(-1500,1500), rng.randint(-1500,1500)
    caster.mana = rng.choice([113., 124., 125., 137., 250., 500.])
    # Include exact integer boundaries with grid groups as well as scattered units.
    offsets = [rng.choice([0, 150, 350, 351, 500, 699, 700, 701, rng.randint(-720,720)]) for _ in range(3)]
    foes = []
    for handle in range(1, rng.randint(3, 26)):
        dx = rng.choice(offsets)
        u = Unit(handle, owner=1, x=caster.x+dx, life=rng.choice([0.,41.,97.,600.,900.]))
        u.y = caster.y + rng.choice([0, 0, 0, rng.randint(-190,190)])
        u.sleeping = u.life > 0 and rng.random() < .05
        u.magic_immune = rng.random() < .1
        u.visible = rng.random() > .08
        foes.append(u)
    sim.units.extend(foes)
    def distance2(a,b):
        return (a.x-b.x)**2 + (a.y-b.y)**2
    valid = [u for u in foes if u.life > 0 and u.visible and not u.magic_immune and not u.sleeping]
    scores = []
    for u in valid:
        if distance2(u,caster) <= row['range']**2 and not any(t.sleeping and distance2(t,u) <= row['area']**2 for t in foes):
            scores.append((sum(distance2(t,u) <= row['area']**2 for t in valid), u))
    best = max((n for n,u in scores), default=0)
    expect = caster.mana >= row['cost'] and best >= 3
    result = decide(sim, caster)
    assert result == expect, (caster.mana,best,sim.orders)
    if expect:
        target = next(u for n,u in scores if n >= min(6, best))
        assert sim.orders == [('Point','breathoffire',(target.x,target.y))]
        totals['breath beyond 350' if distance2(target,caster)>350**2 else 'breath within 350'] += 1
    else:
        totals['breath withheld'] += 1


def devour(sim, row, rng, totals):
    caster = reset_case(sim, row)
    caster.maxlife = 600.
    caster.life = rng.choice([41., 97., 383., 600.])
    caster.maxmana = 200.
    caster.mana = rng.choice([0., 15., 43., 200.])
    sim.env['zzAIC_DevourUntil'][0] = 0.
    enemy = Unit(2, owner=1, x=rng.randint(30,580), life=rng.choice([41.,97.,383.]))
    ally = Unit(3, x=rng.randint(-580,-20), life=600.)
    ally.buffs['BNht'] = 1
    sim.units.extend([ally, enemy])
    sim.accept = False
    assert not decide(sim, caster) and len(sim.orders) == 1
    assert not decide(sim, caster, 1.49) and len(sim.orders) == 1
    sim.accept = rng.choice([True,False])
    assert decide(sim,caster,.02) == sim.accept and len(sim.orders) == 2
    if not sim.accept:
        # Indefinite rejections must not reacquire the early retry until acceptance.
        for _ in range(rng.randint(1,4)):
            old = len(sim.orders)
            assert not decide(sim,caster,row['cd']*.5-.01) and len(sim.orders) == old
            assert not decide(sim,caster,.02) and len(sim.orders) == old+1
        sim.accept = True
        assert decide(sim,caster,row['cd']*.5+.01)
        totals['persistent rejection sequences'] += 1
    old = len(sim.orders)
    assert not decide(sim,caster,row['cd']-.01) and len(sim.orders) == old
    sim.accept = False
    assert not decide(sim,caster,.02) and len(sim.orders) == old+1
    sim.accept = True
    ally.buffs.clear()
    assert not decide(sim,caster,1.51) and len(sim.orders) == old+1
    ally.buffs['BNht'] = 1
    assert decide(sim,caster,1.51) and len(sim.orders) == old+2
    totals['devour sequences'] += 1


def devour_choice(sim, row, rng, totals):
    caster = reset_case(sim, row)
    caster.life = rng.choice([240., caster.maxlife])
    caster.maxmana = 200.
    caster.mana = rng.choice([0., 200.])
    sim.env['zzAIC_DevourUntil'][0] = 0.
    armored = Unit(2, owner=1, x=-rng.randint(340, 500))
    armored.buffs['BUfa'] = 1
    ally = Unit(3, x=rng.randint(340, 500))
    ally.buffs['BNht'] = 1
    case = rng.choice(('melee', 'ranged', 'nonattacker', 'ordinary', 'dead', 'immune',
                       'two enemies', 'friendly armor at risk', 'hard control', 'positive only'))
    ally.melee_attacker = case not in ('nonattacker', 'ranged')
    ally.ranged_attacker = case == 'ranged'
    sim.units.extend([armored, ally])
    if case == 'ordinary':
        ally.buffs = {'Bslo': 1}
    elif case == 'positive only':
        ally.buffs = {'BUfa': 1}
    elif case == 'dead':
        ally.life = 0.
    elif case == 'immune':
        ally.magic_immune = True
    elif case == 'friendly armor at risk':
        ally.buffs['BUfa'] = 1
    elif case == 'two enemies':
        second = Unit(4, owner=1, x=armored.x)
        second.buffs['Bblo'] = 1
        sim.units.append(second)
    elif case == 'hard control':
        armored.owner = 0
        armored.buffs = {'BOhx': 1}
        sim.units.append(Unit(4, owner=1, x=160.))  # Keep the two allied targets in combat.
    scans = sim.env['zzAIC_StatDevour']
    assert decide(sim, caster), case
    expected = ally if case in ('melee', 'ranged') else armored
    assert sim.orders[-1][2] == (expected.x, expected.y), case
    assert 1 <= sim.env['zzAIC_StatDevour'] - scans <= 7
    totals['devour choice ' + case] += 1


def dispel_sleep(sim, row, rng, totals):
    caster = reset_case(sim, row)
    ally = Unit(2, x=rng.randint(280, 495))
    ally.sleeping = True
    other = Unit(3, owner=1, x=-480.)
    case = rng.choice(('sleep', 'positive', 'ordinary', 'immune', 'flag only', 'dead'))
    if case != 'flag only':
        ally.buffs['Bslo' if case == 'ordinary' else 'BUsl'] = 1
    if case == 'positive':
        ally.buffs['BUfa'] = 1
    if case == 'dead':
        ally.life = 0.
    ally.magic_immune = case == 'immune'
    sim.units.extend([other, ally])
    if case == 'sleep':
        layout = rng.choice(('center', 'edge', 'unreachable', 'nearby armor'))
        if layout in ('edge', 'unreachable'):
            ally.x = row['range'] + row['area'] * .75
            if layout == 'edge':
                sim.units.append(Unit(4, x=row['range'] - 1.))
        if layout == 'nearby armor':
            armored = Unit(4, x=ally.x + 1.)
            armored.buffs['BUfa'] = 1
            sim.units.append(armored)
        case = layout
    expected = case in ('center', 'edge')
    assert decide(sim, caster) == expected, case
    if expected:
        x, y = sim.orders[-1][2]
        assert x*x + y*y <= row['range']**2
        assert (x-ally.x)**2 + y*y <= row['area']**2

    totals['dispel ' + case] += 1


def burn_target(sim, row, rng, totals):
    caster = reset_case(sim, row)
    recovering = Unit(2, owner=1, x=rng.randint(120, 410), life=300.)
    recovering.buffs[rng.choice(('ACde', 'Advm'))] = 1
    back = Unit(3, owner=1, x=rng.randint(180, 425), life=525.)
    recovering.mana = back.mana = rng.randint(100, 200)
    case = rng.choice(('both', 'finisher', 'no devour', 'immune back', 'out of range', 'empty back'))
    if case == 'finisher':
        recovering.life = rng.randint(1, 100)
    if case == 'no devour':
        recovering.buffs.clear()
    if case == 'immune back':
        back.magic_immune = True
    if case == 'out of range':
        back.x = 620.
    if case == 'empty back':
        back.mana = 0.
    targets = [recovering, back]
    rng.shuffle(targets)
    sim.units.extend(targets)
    assert decide(sim, caster), case
    assert sim.orders[-1][2] == (back if case == 'both' else recovering,), case
    totals['burn ' + case] += 1



def armor_budget(sim, rows, rng, totals):
    row = rows['ACfa']
    caster = reset_case(sim, row)
    offensive = rng.choice((True, False))
    if offensive:
        caster.buffs['ACcl'] = 1
    caster.life = 900.
    caster.mana = rng.choice((40., 119., 120., 159., 159.99, 160., 200., 400.))
    caster.maxmana = 400.
    patient = Unit(55, life=rng.choice((400., 449.99, 450., 800., 1000.)))
    patient.melee_attacker = True
    caster.x = rng.randint(-1500, 1500)
    patient.x = caster.x + rng.randint(50, 500)
    foe = Unit(56, owner=1, x=caster.x + 100.)
    sim.units.extend((patient, foe))
    sim.now = rng.choice((1., 100., 10000.))
    age = rng.choice((None, 0., 3.99, 4., 4.01))
    if age is not None:
        sim.call('TrackState', patient)
        save('units', patient.handle, 87, sim.now-age)
    covered = rng.choice((False, False, True))
    if covered:
        patient.buffs['BUfa'] = 1
    reserved = rng.choice((False, False, True))
    if reserved:
        sim.call('TrackState', patient)
        save('units', patient.handle, 202, sim.now+.75)
    reserve = rows['ACcl']['cost'] if offensive else 0
    expected = (age is not None and age < 4. and not covered and not reserved
                and (patient.life/patient.maxlife < .45 or caster.mana-row['cost'] >= reserve))
    scans = sim.counts['range_scans']
    assert sim.call('CastOne', caster, row['i'], sim.now) == int(expected)
    assert sim.counts['range_scans']-scans <= 2
    assert len(sim.orders) == int(expected)
    totals['armor permitted' if expected else 'armor withheld'] += 1


def howl_coverage(sim, row, rng, totals):
    caster = reset_case(sim, row)
    caster.mana = 200.
    foes = [Unit(h, owner=1, x=rng.randint(30, 200)) for h in (1, 2, 3)]
    for foe in foes:
        foe.melee_attacker = True
    sim.units.extend(foes)
    assert sim.call('CastOne', caster, row['i'], sim.now) == 1
    wait = rng.choice((.1, .74, .75, .76, 1.5))
    buffed = rng.choice((False, True))
    if buffed:
        for foe in foes:
            foe.buffs['BNht'] = 1
    expected = wait >= .75 and not buffed
    assert sim.call('CastOne', caster, row['i'], sim.now+wait) == int(expected)
    assert len(sim.orders) == 1+int(expected)
    totals['howl early cleanse' if expected else 'howl coverage held'] += 1


def cheap_fallback(sim, rows, rng, totals):
    armor, chain = rows['ACfa'], rows['ACcl']
    caster = reset_case(sim, armor)
    caster.buffs['ACcl'] = 1
    caster.life = 900.
    caster.maxmana = 1000.
    caster.mana = rng.choice((119., 120., 150., 299.))
    foe = Unit(1, owner=1, x=rng.randint(30, 400))
    foe.magic_immune = rng.choice((False, True))
    sim.units.append(foe)
    expected = caster.mana >= chain['cost'] and not foe.magic_immune
    assert decide(sim, caster) == expected
    assert len(sim.orders) == int(expected)
    if expected:
        assert sim.orders[-1][1] == 'chainlightning'
    totals['cheap fallback cast' if expected else 'cheap fallback withheld'] += 1


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('map',type=Path)
    parser.add_argument('--seconds',type=int,default=900)
    args=parser.parse_args()
    rows={r['id']:r for r in data}
    check_objects(args.map,rows)
    patch=(root/'Blizzard_patched.j').read_bytes()
    sim=catalog_scenario(patch.decode('latin1'))
    read_state = sim.env['GetUnitState']
    sim.env['GetUnitState'] = lambda u,key: float(u.maxmana) if key == 'maxmana' and hasattr(u,'maxmana') else read_state(u,key)
    # Other campaign IDs may override the stock object. Keep their previous targeting and rejection policy.
    for aid in ('ANbf', 'ANcf', 'A60R', 'A61G'):
        row = rows[aid]
        caster = reset_case(sim, row)
        sim.units.extend(Unit(k, owner=1, x=row['range'] - 1.) for k in (1, 2, 3))
        assert not decide(sim, caster), aid
    for aid in ('A61H', 'A637'):
        row = rows[aid]
        caster = reset_case(sim, row)
        sim.call('CastRejected', caster.handle, row['i'], sim.now)
        assert not sim.call('Ready', caster, caster.handle, row['i'], 500, sim.now + 1.5), aid
        assert sim.call('Ready', caster, caster.handle, row['i'], 500, sim.now + row['cd'] * .5), aid
    start=time.monotonic()
    print('SOAK START',datetime.now().astimezone().isoformat(), 'patch SHA256',hashlib.sha256(patch).hexdigest(),flush=True)
    totals=Counter()
    scenarios=0
    next_report=60
    while time.monotonic()-start < args.seconds or not scenarios:
        rng=random.Random(scenarios)
        breath(sim,rows['ACbc'],rng,totals)
        devour(sim,rows[rng.choice(['ACde','Advm'])],rng,totals)
        devour_choice(sim,rows[rng.choice(['ACde','Advm'])],rng,totals)
        dispel_sleep(sim,rows['Adsm'],rng,totals)
        burn_target(sim,rows['Ambb'],rng,totals)
        armor_budget(sim,rows,rng,totals)
        howl_coverage(sim,rows['Acht'],rng,totals)
        cheap_fallback(sim,rows,rng,totals)
        scenarios+=1
        elapsed=time.monotonic()-start
        if elapsed>=next_report:
            print('SOAK',round(elapsed,1),'seconds',scenarios,'eight-case batches',flush=True)
            next_report+=60
    print('SOAK PASS',datetime.now().astimezone().isoformat(),round(time.monotonic()-start,2),'seconds',scenarios,'eight-case batches',dict(totals),flush=True)


if __name__=='__main__':
    main()
