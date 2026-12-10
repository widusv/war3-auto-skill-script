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
from test_runtime import Unit, catalog_scenario, data, decide, reset_case, root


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
    for aid in ('ACbc', 'ACde', 'Advm', 'A60Q'):
        fields = changes.get(aid, {})
        base = base_rows['ANso' if aid == 'A60Q' else aid]
        for key, field, slk in [('range','aran','Rng1'), ('cd','acdn','Cool1'), ('cost','amcs','Cost1'), ('area','aare','Area1')]:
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
        scenarios+=1
        elapsed=time.monotonic()-start
        if elapsed>=next_report:
            print('SOAK',round(elapsed,1),'seconds',scenarios,'layout/sequence pairs',flush=True)
            next_report+=60
    print('SOAK PASS',datetime.now().astimezone().isoformat(),round(time.monotonic()-start,2),'seconds',scenarios,'pairs',dict(totals),flush=True)


if __name__=='__main__':
    main()
