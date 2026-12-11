"""Execute selected runtime JASS control flow against mocked 1.27 natives.
Offline regression and native-call comparisons. This is not the Warcraft engine or an FPS benchmark.
Run from the repository root with python _aicast/test_runtime.py.
Historical comparisons use the fixed pre-optimization commit 651d0b9.
"""
from pathlib import Path
from collections import defaultdict, Counter
import ast
import math
import random
import re
import json
import subprocess

root = Path(__file__).parent
source = (root / 'zz_lib.j').read_text(encoding='utf-8')
globals_source = (root / 'zz_globals.j').read_text(encoding='utf-8')

def expression(text):
    text = re.sub(r'\btrue\b', 'True', text)
    text = re.sub(r'\bfalse\b', 'False', text)
    text = re.sub(r'\bnull\b', 'None', text)
    return re.sub(r'\bfunction (\w+)', r'\1', text)

def body(name, text=None):
    if text is None:
        text = source
    return re.search(r'function ' + name + r' takes .*?\n(.*?)endfunction', text, re.S).group(1)

def compile_jass(name, env, text=None):
    if text is None:
        text = source
    header = re.search(r'function ' + name + r' takes (.*?) returns \w+', text).group(1)
    args = [] if header == 'nothing' else [x.split()[-1] for x in header.split(',')]
    lines = body(name, text).splitlines()
    local_names = set(args)
    for line in lines:
        m = re.match(r'\s*local \w+ (\w+)', line)
        if m:
            local_names.add(m[1])
    assigned = set(re.findall(r'(?m)^\s*set (\w+)\s*=', body(name, text))) - local_names
    out = ['def ' + name + '(' + ', '.join(args) + '):']
    if assigned:
        out.append('    global ' + ', '.join(sorted(assigned)))
    indent = 1
    for raw in lines:
        line = raw.split('//')[0].strip()
        if not line:
            continue
        if line in ('endif', 'endloop'):
            indent -= 1
            continue
        if line.startswith('elseif ') or line == 'else':
            indent -= 1
        if line.startswith('local '):
            m = re.match(r'local \w+ (\w+)(?: = (.*))?$', line)
            line = m[1] + ' = ' + expression(m[2] or 'null')
        elif line.startswith('set '):
            line = expression(line[4:])
        elif line.startswith('call '):
            line = expression(line[5:])
        elif line == 'loop':
            line = 'while True:'
        elif line.startswith('exitwhen '):
            line = 'if ' + expression(line[9:]) + ': break'
        elif line.startswith('elseif '):
            line = 'elif ' + expression(line[7:-5]) + ':'
        elif line.startswith('if '):
            line = 'if ' + expression(line[3:-5]) + ':'
        elif line == 'else':
            line = 'else:'
        elif line.startswith('return'):
            line = expression(line)
        else:
            raise AssertionError(raw)
        out.append('    ' * indent + line)
        if line.endswith(':'):
            indent += 1
    # JASS integer division truncates toward zero. Python's / always returns real.
    class IntegerDivision(ast.NodeTransformer):
        def visit_BinOp(self, node):
            self.generic_visit(node)
            if isinstance(node.op, ast.Div):
                return ast.copy_location(ast.Call(
                    func=ast.Name(id='jass_divide', ctx=ast.Load()),
                    args=[node.left, node.right], keywords=[]), node)
            return node
    tree = IntegerDivision().visit(ast.parse('\n'.join(out)))
    ast.fix_missing_locations(tree)
    env['jass_divide'] = lambda a, b: int(a / b) if isinstance(a, int) and isinstance(b, int) else a / b
    exec(compile(tree, name, 'exec'), env)

class Unit:
    def __init__(self, handle, owner=0, x=0, hero=False, life=500, undead=False):
        self.handle, self.owner, self.x, self.y = handle, owner, x, 0
        self.hero, self.life, self.undead = hero, life, undead
        self.type, self.buffs, self.mana, self.maxlife = 1, {}, 500, 1000

state = {}
world = []
clock = 100.0
current_enum = None
range_calls = 0
player_enums = 0
visits = Counter()

def load(table, parent, key, default=0):
    return state.get((table, parent), {}).get(key, default)
def save(table, parent, key, value):
    state.setdefault((table, parent), {})[key] = value
    return True
def flush(table, parent):
    state.pop((table, parent), None)
def has(table, parent, key):
    return key in state.get((table, parent), {})
def remove(table, parent, key):
    state.get((table, parent), {}).pop(key, None)
def enumerate_player(group, player, predicate):
    global player_enums
    player_enums += 1
    group[:] = [u for u in world if u.owner == player and u.type]
def enumerate_range(group, x, y, radius, predicate):
    group.clear()
    for unit in world:
        if not unit.type or (unit.x-x)**2 + (unit.y-y)**2 > radius**2:
            continue
        if predicate is not None:
            env['filter_unit'] = unit
            if not predicate():
                continue
        group.append(unit)
def for_group(group, callback):
    global current_enum
    for u in list(group):
        if u.type:
            current_enum = u
            callback()
def count_enemies(player, x, y, radius):
    global range_calls
    range_calls += 1
    return 3

env = dict(GetUnitCurrentOrder=lambda u:851983, GetHandleId=lambda u: u.handle,
    GetUnitTypeId=lambda u: u.type if u else 0,
    GetWidgetLife=lambda u: float(u.life),
    GetUnitAbilityLevel=lambda u, a: u.buffs.get(a, 0),
    GetUnitState=lambda u, key: float({'life': u.life, 'maxlife': u.maxlife, 'mana': u.mana, 'maxmana': 1000}[key]),
    IsUnitType=lambda u, key: {
        'hero':u.hero, 'undead':u.undead, 'dead':u.life<.405,
        'structure':getattr(u, 'structure', False),
        'flying':getattr(u, 'flying', False),
        'magic_immune':getattr(u, 'magic_immune', False),
    }.get(key, False),
    IsUnitEnemy=lambda u,p:u.owner != p, IsUnitAlly=lambda u,p:u.owner == p,
    IsUnitVisible=lambda u,p:True, UnitIsSleeping=lambda u:getattr(u,'sleeping',False),
    GetOwningPlayer=lambda u:u.owner, GetUnitX=lambda u:u.x, GetUnitY=lambda u:u.y,
    GetUnitLevel=lambda u:3,
    SaveUnitHandle=save, SaveReal=save, SaveInteger=save,
    LoadUnitHandle=lambda *a:load(*a, default=None), LoadReal=load, LoadInteger=load,
    HaveSavedHandle=has, HaveSavedReal=has, HaveSavedInteger=has, RemoveSavedReal=remove, FlushChildHashtable=flush,
    GroupClear=lambda g:g.clear(), GroupEnumUnitsOfPlayer=enumerate_player,
    GroupEnumUnitsInRange=enumerate_range, FirstOfGroup=lambda g:g[0] if g else None,
    GroupRemoveUnit=lambda g,u:g.remove(u), GroupAddUnit=lambda g,u:g.append(u),
    ForGroup=for_group, GetEnumUnit=lambda:current_enum,
    GetPlayerController=lambda p:'USER' if p==0 else 'OTHER', MAP_CONTROL_USER='USER',
    Player=lambda p:p, TimerGetElapsed=lambda t:clock,
    zzAIC_CountUserPlayers=lambda:1, zzAIC_CountEnemies=count_enemies,
    zzAIC_ProcessUnit=lambda u:visits.update([u.handle]),
    zzAIC_Mod=lambda a,b:a%b, R2I=int, I2R=float,
    UNIT_TYPE_ANCIENT='ancient', UNIT_TYPE_MECHANICAL='mechanical', UNIT_TYPE_FLYING='flying', UNIT_TYPE_HERO='hero', UNIT_TYPE_UNDEAD='undead', UNIT_TYPE_DEAD='dead', UNIT_TYPE_STRUCTURE='structure', UNIT_TYPE_MAGIC_IMMUNE='magic_immune',
    UNIT_STATE_LIFE='life', UNIT_STATE_MAX_LIFE='maxlife', UNIT_STATE_MANA='mana', UNIT_STATE_MAX_MANA='maxmana')
for raw in globals_source.splitlines():
    line=raw.strip()
    m=re.match(r'(?:constant )?(\w+)\s+(array\s+)?(zzAIC_\w+)(?:\s*=\s*(.*))?$',line)
    if not m:
        continue
    typ, array, name, initial=m.groups()
    if array:
        env[name]=defaultdict(lambda:0)
    else:
        env[name]=eval(expression(initial),env) if initial else None
for name in ('EnemyEligible','TrackState','CleanupState','Reserve','Expired','Ready','NoTarget','DelayCast',
             'CastSuccess','CastOne','NearbyEnemies','ProcessQueued','Main','HasBuff','HpPct','PickHeal'):
    compile_jass('zzAIC_'+name, env)
def call(name,*args):
    return env['zzAIC_'+name](*args)
def reset_registry():
    state.clear()
    for k in ('StateHead','StateCursor','StateCount'):
        env['zzAIC_'+k]=0

# First-order preservation, cooldown/reservation separation, repeat registration.
a=Unit(10)
call('TrackState',a)
save(None,10,40,97)
save(None,10,2,851983)
call('TrackState',a)
assert load(None,10,40)==97 and load(None,10,2)==851983 and env['zzAIC_StateCount']==1
env['zzAIC_AbilCd'][100]=45
call('CastSuccess',a,10,100,100.)
call('Reserve',a,100.)
assert load(None,10,2100)==145. and load(None,10,200)==102.
assert not call('Expired',a,101.) and call('Expired',a,103.)

# Removed units reclaimed in bounded passes, corpses/heroes retain cooldowns.
reset_registry()
units=[Unit(i+1) for i in range(40)]
for u in units:call('TrackState',u)
units[0].life=0
units[1].hero=True; units[1].life=0
save(None,1,2100,999.)
for u in units[2:]:u.type=0
call('CleanupState')
assert env['zzAIC_StateCount']==24
for _ in range(10):call('CleanupState')
assert env['zzAIC_StateCount']==2 and load(None,1,2100)==999.
units[0].life=500
call('TrackState',units[0])
assert load(None,1,2100)==999.
# Engine handle reuse preserves the linked-list position and clears stale state.
b=Unit(1)
call('TrackState',b)
assert env['zzAIC_StateCount']==2 and load(None,1,2100)==0
b.type=0; units[1].type=0
for _ in range(3):call('CleanupState')
assert env['zzAIC_StateHead']==0 and not state
print('PASS state lifecycle, resurrection, handle reuse, cooldown/reservation isolation')

# Waiting must skip target enumeration and never trigger no-target backoff.
i=7
env['zzAIC_AbilOrder'][i]='blizzard'; env['zzAIC_AbilRole'][i]=1
assert call('DelayCast',a,i,100.)
assert call('CastOne',a,i,100.5)==2
assert not call('DelayCast',a,i,101.5)
call('NoTarget',10,i,102.)
assert load(None,10,3000+i)==103.5
assert not has(None,10,1000+i)
env['zzAIC_AbilRole'][i]=2
call('NoTarget',10,i,104.)
assert load(None,10,3000+i)==104.5
env['zzAIC_AbilOrder'][i]='sleep'; remove(None,10,3000+i)
call('NoTarget',10,i,106.)
assert not has(None,10,3000+i)
env['zzAIC_AbilValid'][i]=1; env['zzAIC_AbilId'][i]='Axyz'
assert not call('Ready',a,10,i,500,110.)
a.buffs['Axyz']=1
assert call('Ready',a,10,i,500,110.)
print('PASS pending delay, no-target retry, Sleep exemption, actual ability gate')

# The exact-query cache distinguishes flags, owner, origin and range.
env['zzAIC_NearCount']=0; range_calls=0
a.x=0
call('NearbyEnemies',a,900.);call('NearbyEnemies',a,900.)
assert range_calls==1
for flag in ('zzAIC_SkipImmune','zzAIC_EnumGround','zzAIC_EnumStruct'):
    env[flag]=1;call('NearbyEnemies',a,900.)
a.x=1;call('NearbyEnemies',a,900.)
a.owner=1;call('NearbyEnemies',a,900.)
call('NearbyEnemies',a,600.)
assert range_calls==7
for flag in ('zzAIC_SkipImmune','zzAIC_EnumGround','zzAIC_EnumStruct'):env[flag]=0
a.owner=0
print('PASS exact-query cache isolation')

# Snapshots must cover every unit once per cycle and skip changed ownership.
for count,stride in ((20,2),(80,4),(180,6)):
    reset_registry();world[:]=[Unit(j+1) for j in range(count)]
    visits.clear();player_enums=0
    env['zzAIC_Batches']={j:[] for j in range(6)}
    env['zzAIC_G1']=[];env['zzAIC_Seen']=count;env['zzAIC_BatchPhase']=0
    for tick in range(60):
        clock=200.+tick*.25
        call('Main')
    assert set(visits.values())=={60//stride}, (count,visits)
    assert player_enums==60//stride,player_enums
    print(f'PASS {count} units, {stride} ticks/cycle: {player_enums} full enumerations versus 60 previously')
# New units join next cycle, old snapshots skip transfers/removals.
world[:]=[Unit(j+1) for j in range(180)]
visits.clear();env['zzAIC_BatchPhase']=0
call('Main')
world[1].owner=1;world[2].type=0
new=Unit(1000);world.append(new)
for _ in range(12):
    clock+=.25;call('Main')
assert visits[2]==0 and visits[3]==0 and visits[1000]>0
print('PASS new units, removed units and ownership changes during snapshots')

# Empty worlds and changing stride must still process each snapshot exactly once.
reset_registry();env['zzAIC_BatchPhase']=0;env['zzAIC_Seen']=0
for count in (0,180,180,20,20,80,80,0,0):
    world[:]=[Unit(j+1) for j in range(count)]
    visits.clear();player_enums=0
    call('Main')
    stride=env['zzAIC_Stride']
    for _ in range(stride-1):
        clock+=.25;call('Main')
    assert env['zzAIC_BatchPhase']==0 and player_enums==1
    assert dict(visits)=={j+1:1 for j in range(count)}
print('PASS empty snapshots and adaptive stride transitions')

# Healing uses real picker control flow, mocked allies/native states.
world[:]=[Unit(100,life=400),Unit(101,life=200),Unit(102,life=100,undead=True)]
env['zzAIC_G2']=[];env['zzAIC_AbilRange'][i]=600.;env['zzAIC_AbilSelf'][i]=1
for arr in ('zzAIC_AbilBuff','zzAIC_AbilBuff2','zzAIC_AbilBuff3'):env[arr][i]=0
env['zzAIC_AbilHoly'][i]=1
assert call('PickHeal',world[0],i) is world[1]
env['zzAIC_AbilHoly'][i]=0;env['zzAIC_AbilBuff'][i]='Brej'
world[1].buffs['Brej']=1;world[2].buffs['Brej']=1
assert call('PickHeal',world[0],i) is world[0]
print('PASS Holy Light living-ally filter and Rejuvenation buff deduplication')

# Actual order handler preserves the first command and avoids synthetic writes.
compile_jass('zzAIC_OnOrder', env)
reset_registry()
ordered = Unit(400)
order_event = 'point'
order_id = 851986
order_target = Unit(401)
env.update(GetOrderedUnit=lambda:ordered, GetIssuedOrderId=lambda:order_id,
    GetTriggerEventId=lambda:order_event, GetLocalPlayer=lambda:0,
    GetOrderPointX=lambda:123., GetOrderPointY=lambda:456.,
    GetOrderTarget=lambda:order_target, SaveWidgetHandle=save, RemoveSavedHandle=remove,
    EVENT_PLAYER_UNIT_ISSUED_ORDER='immediate',
    EVENT_PLAYER_UNIT_ISSUED_POINT_ORDER='point',
    EVENT_PLAYER_UNIT_ISSUED_TARGET_ORDER='target')
env['zzAIC_Online']=False;env['zzAIC_SelfIssue']=False
call('OnOrder'); call('TrackState', ordered)
assert load(None,400,0)==1 and load(None,400,40)==clock
assert load(None,400,2)==order_id and load(None,400,3)==123.
order_event='target';call('OnOrder')
assert load(None,400,5) is order_target
order_event='immediate';call('OnOrder')
assert not has(None,400,5)
before={key: values.copy() for key, values in state.items()}
env['zzAIC_SelfIssue']=True;call('OnOrder');assert state==before
env['zzAIC_SelfIssue']=False;env['zzAIC_Online']=True
call('OnOrder');assert state==before
env['zzAIC_Online']=False
print('PASS first player order, stale target cleanup, synthetic orders and online gate')

# Lightning Shield must reach the dedicated picker through its real role 3 route.
compile_jass('zzAIC_ShieldTargetEngaged',env)
compile_jass('zzAIC_PickShieldTarget',env)
reset_registry()
caster=Unit(500,x=-100);crowded=Unit(501,x=0);shielded=Unit(502,x=40)
sleeping=Unit(503,x=10);reserved=Unit(504,x=20);eligible=Unit(505,x=400)
crowded.owner=1; shielded.buffs['Blsh']=1; sleeping.sleeping=True
world[:]=[caster,crowded,shielded,sleeping,reserved,eligible,Unit(506,owner=1,x=430)]
call('Reserve',reserved,clock)
env['zzAIC_G2']=[];env['zzAIC_G3']=[]
assert call('PickShieldTarget',caster,600.) is eligible
issued=[]
env['zzAIC_DoTarget']=lambda u,index,target:issued.append((u,index,target)) or True
env['zzAIC_AbilRole'][i]=3;env['zzAIC_AbilShield'][i]=1
env['zzAIC_AbilRange'][i]=600.;env['zzAIC_NearCount']=0
assert call('CastOne',caster,i,clock)==1
assert issued==[(caster,i,eligible)] and not call('Expired',eligible,clock)
print('PASS Lightning Shield role routing, crowding, sleep, buff and reservation filters')

# Possession uses the same retry/cooldown gates, including native order rejection.
compile_jass('zzAIC_TryPossess',env)
reset_registry();caster.life=200
pi=12;env['zzAIC_PossessCount']=1;env['zzAIC_PossessIdx'][0]=pi
env['zzAIC_AbilId'][pi]='Apos';caster.buffs['Apos']=1
env['zzAIC_AbilValid'][pi]=1;env['zzAIC_AbilCost'][pi]=100
env['zzAIC_AbilCd'][pi]=80.;env['zzAIC_AbilOrder'][pi]='possession'
possession_searches=[]
def pick_possession(u,r):
    possession_searches.append(u)
    return None
env['zzAIC_PickPossessTarget']=pick_possession
assert not call('TryPossess',caster,500,clock)
assert len(possession_searches)==1
assert not call('TryPossess',caster,500,clock+.5)
assert len(possession_searches)==1
clock+=2.
env['zzAIC_PickPossessTarget']=lambda u,r:eligible
env['zzAIC_DoTarget']=lambda *args:False
assert not call('TryPossess',caster,500,clock)
assert load(None,500,2000+pi)==clock+30.
clock+=31.;env['zzAIC_DoTarget']=lambda *args:True
assert call('TryPossess',caster,500,clock)
assert load(None,500,2000+pi)==clock+80.
print('PASS Possession no-target retry, rejected-order cooldown and successful bookkeeping')

# Exercise ProcessUnit itself to prove all state toggles respect player quiet time.
compile_jass('zzAIC_ProcessUnit',env)
reset_registry();clock=500.;caster.life=500
updates=[]
env.update(IsUnitIllusion=lambda u:False, IsUnitPaused=lambda u:False,
    IsUnitHidden=lambda u:False, zzAIC_DoomBuff=lambda u:None,
    zzAIC_DefendUpdate=lambda *a:updates.append('defend'),
    zzAIC_EtherealUpdate=lambda *a:updates.append('ethereal'),
    zzAIC_ImmolationUpdate=lambda *a:updates.append('immolation'),
    zzAIC_BerserkUpdate=lambda *a:updates.append('berserk'),
    zzAIC_TryCast=lambda *a:False, UNIT_TYPE_STRUCTURE='structure')
env['zzAIC_OID_ATTACK']=851983
call('TrackState',caster);save(None,500,40,clock)
call('ProcessUnit',caster);assert not updates
clock+=3.;call('ProcessUnit',caster)
assert updates==['defend','ethereal','immolation','berserk']
print('PASS player quiet time precedes all four automatic state toggles')

# Cold idle skips registry/position work, but not buffs or pending restores.
idle = Unit(501)
idle_calls = Counter()
idle_env = dict(env, GetUnitCurrentOrder=lambda unit:unit.order,
    zzAIC_DoomBuff=lambda unit:idle_calls.update(['doom']),
    zzAIC_TrackState=lambda unit:idle_calls.update(['track']),
    zzAIC_TryRestore=lambda *args:idle_calls.update(['restore']),
    zzAIC_TryCast=lambda *args:idle_calls.update(['cast']),
    GetUnitX=lambda unit:idle_calls.update(['x']) or unit.x,
    GetUnitY=lambda unit:idle_calls.update(['y']) or unit.y,
    zzAIC_NearCount=7)
compile_jass('zzAIC_ProcessUnit', idle_env)
process = idle_env['zzAIC_ProcessUnit']
idle.order = 0
process(idle)
assert idle_calls == Counter({'doom':1}) and idle_env['zzAIC_NearCount'] == 7
save(None, idle.handle, 10, 1)
idle_calls.clear()
process(idle)
assert idle_calls == Counter(doom=1, track=1, x=2, y=2, restore=1)
remove(None, idle.handle, 10)
# Movement retains displacement protection without evaluating skills.
idle_calls.clear()
idle.order = 851986
idle.x = 21
process(idle)
assert idle_calls == Counter(doom=1, track=1, x=2, y=2)
assert load(None, idle.handle, 82) == clock
# Attack and idle at the exact combat-hold boundary still evaluate skills.
idle.order = idle_env['zzAIC_OID_ATTACK']
process(idle)
assert idle_calls['cast'] == 1 and load(None, idle.handle, 83) == clock
idle.order = 0
clock += idle_env['zzAIC_COMBAT_HOLD']
process(idle)
assert idle_calls['cast'] == 2
clock += .25
process(idle)
assert idle_calls['cast'] == 2 and idle_calls['track'] == 3
print('PASS cold idle skips state/position work; buffs, pending restore, movement and combat boundary preserved')

# Sleep configuration and picker/threshold remain identical to the prior build.
old_source=subprocess.check_output(['git','show','651d0b9:_aicast/zz_lib.j'],text=True,encoding='utf-8')
def normalized(text):
    return '\n'.join(x.strip() for x in text.splitlines() if 'set zzAIC_StatScan =' not in x)
for name in ('zzAIC_PickDebuff','zzAIC_DelayCast','zzAIC_CountEnemies'):
    assert normalized(body(name))==normalized(body(name,old_source)),name
sleep_line='if (zzAIC_AbilOrder[i] != "sleep") or (zzAIC_CountEnemies(GetOwningPlayer(u), GetUnitX(u), GetUnitY(u), 900.0) >= 2) then'
assert sleep_line in source and sleep_line in old_source
old_data=json.loads(subprocess.check_output(['git','show','651d0b9:_aicast/abilities.json'],text=True,encoding='utf-8'))
data=json.loads((root/'abilities.json').read_text(encoding='utf-8'))
assert [dict(x, role=10) for x in old_data if x['order']=='sleep']==[x for x in data if x['order']=='sleep']
count=len(data)
key_sets=[set(range(base,base+count)) for base in (1000,2000,3000,4000)]
assert all(not (a&b) for j,a in enumerate(key_sets) for b in key_sets[j+1:])
assert all(200 not in keys for keys in key_sets)
assert '100 + i' not in source and '100 + best' not in source
print('PASS manual-only Sleep slots and preserved picker/threshold and disjoint state key ranges')


class Scenario:
    """Spatial native mocks with isolated hashtables and deterministic group order.

    Range tests use unit centers. Warcraft collision bounds, VM time, animation,
    pathfinding, save loading and actual order acceptance require the engine.
    """
    def __init__(self, text):
        self.text = text
        self.units = []
        self.now = 100.0
        self.filter_unit = None
        self.enum_unit = None
        self.counts = Counter()
        self.processed = Counter()
        self.env = dict(env)
        for raw in globals_source.splitlines():
            match = re.match(r'\s*(?:constant )?(\w+)\s+(array\s+)?(zzAIC_\w+)(?:\s*=\s*(.*))?$', raw)
            if match:
                typ, array, name, initial = match.groups()
                self.env[name] = defaultdict(int) if array else eval(expression(initial), self.env) if initial else 0
        self.env.update(
            zzAIC_HT='units', zzAIC_TypeHT='types',
            zzAIC_G1=[], zzAIC_G2=[], zzAIC_G3=[],
            zzAIC_Batches={index: [] for index in range(6)},
            TimerGetElapsed=lambda timer:self.now,
            GetPlayerId=lambda player:player, RMinBJ=min, RMaxBJ=max, IMinBJ=min,
            GetFilterUnit=lambda:self.filter_unit,
            GetEnumUnit=lambda:self.enum_unit,
            GroupEnumUnitsInRange=self.enumerate_range,
            GroupEnumUnitsOfPlayer=self.enumerate_player,
            ForGroup=self.for_group,
            IsUnitEnemy=lambda unit, player:unit.owner == 1 - player,
            IsUnitAlly=lambda unit, player:unit.owner == player,
            IsUnitVisible=lambda unit, player:getattr(unit, 'visible', True),
            IsUnitHidden=lambda unit:getattr(unit, 'hidden', False),
            UnitIsSleeping=lambda unit:getattr(unit, 'sleeping', False),
            UnitCountBuffsEx=self.count_buffs,
            IsUnitType=self.is_unit_type,
            SquareRoot=math.sqrt,
            zzAIC_ProcessUnit=lambda unit:self.processed.update([unit.handle]),
            zzAIC_CountUserPlayers=lambda:1,
            zzAIC_TryPossess=lambda *args:False,
        )
        for kind in ('structure', 'flying', 'magic_immune', 'summoned', 'melee_attacker', 'ranged_attacker'):
            self.env['UNIT_TYPE_' + kind.upper()] = kind
        self.compile('FilterEnemy', 'FilterAlly')
        if re.search(r'function zzAIC_EnemyEligible takes ', self.text):
            self.compile('EnemyEligible')
        self.env['zzAIC_FE'] = self.env['zzAIC_FilterEnemy']
        self.env['zzAIC_FA'] = self.env['zzAIC_FilterAlly']

    def count_buffs(self, unit, positive, negative, *flags):
        self.counts['buff_queries'] += 1
        return sum(unit.buffs.get(buff, 0) for buff in
                   (('Bblo', 'Binf', 'BUfa') if positive else ()) +
                   (('Bslo', 'Bcri', 'BNht', 'BUsl', 'BOhx', 'Bply', 'BNso', 'BNsi') if negative else ()))

    @staticmethod
    def is_unit_type(unit, kind):
        if kind == 'dead':
            return getattr(unit, 'dead', unit.life < .405)
        return getattr(unit, kind, False)

    def compile(self, *names):
        for name in names:
            compile_jass('zzAIC_' + name, self.env, self.text)

    def call(self, name, *args):
        return self.env['zzAIC_' + name](*args)

    def enumerate_range(self, group, x, y, radius, predicate):
        self.counts['range_scans'] += 1
        group.clear()
        for unit in self.units:
            if unit.type and (unit.x - x) ** 2 + (unit.y - y) ** 2 <= radius ** 2:
                self.counts['spatial_candidates'] += 1
                self.filter_unit = unit
                if predicate is None or predicate():
                    group.append(unit)

    def enumerate_player(self, group, player, predicate):
        self.counts['player_scans'] += 1
        group[:] = [unit for unit in self.units if unit.type and unit.owner == player]
        self.counts['enumerated_units'] += len(group)

    def for_group(self, group, callback):
        for unit in list(group):
            if unit.type:
                self.enum_unit = unit
                callback()


def setup_aoe(text):
    scenario = Scenario(text)
    scenario.compile('CountTargets', 'CountVulnAllies', 'CountSleepers', 'FindAoe', 'HpPct')
    if 'function zzAIC_CountAoe ' in text:
        scenario.compile('CountAoe')
    return scenario


# Both death signals exclude corpses; units dying after capture do not count as processed.
snapshot = Scenario(source)
snapshot.compile('Main', 'CleanupState', 'ProcessQueued', 'ProcessUnit', 'TrackState')
snapshot.env.update(GetUnitCurrentOrder=lambda unit:0, zzAIC_DoomBuff=lambda unit:None)
corpse, flagged, living, late = Unit(601, life=0), Unit(602), Unit(603), Unit(604)
flagged.dead = True
snapshot.units = [corpse, flagged, living, late]
snapshot.call('TrackState', corpse)
save('units', corpse.handle, 2100, 999.)
snapshot.call('Main')
assert snapshot.env['zzAIC_Seen'] == snapshot.env['zzAIC_StatEnum'] == 2
assert snapshot.env['zzAIC_Batches'][0] == [living]
assert snapshot.env['zzAIC_Batches'][1] == [late]
assert snapshot.env['zzAIC_StatProcess'] == 1
late.dead = True
snapshot.now += .25
snapshot.call('Main')
assert snapshot.env['zzAIC_StatProcess'] == 1 and snapshot.env['zzAIC_LastProcess'] == 0
assert load('units', corpse.handle, 2100) == 999.
corpse.life = 500
snapshot.now += .25
snapshot.call('Main')
assert snapshot.env['zzAIC_Batches'][0] == [corpse]
assert snapshot.env['zzAIC_StatProcess'] == 2 and load('units', corpse.handle, 2100) == 999.
print('PASS dead units excluded from active snapshots/counts; resurrection retains state and rejoins')


# One neighborhood scan preserves the previous two-query eligibility result.
scenario = Scenario(source)
scenario.compile('EnemyEligible', 'ShieldTargetEngaged')
scenario.env['zzAIC_G3'] = []
scenario.env['zzAIC_Player'] = 0
scenario.env['zzAIC_EnumStruct'] = 0
scenario.env['zzAIC_EnumGround'] = 0
scenario.env['zzAIC_SkipImmune'] = 1
for allies, enemies, invalid in ((1, 1, ()), (2, 1, ()), (0, 1, ()), (1, 0, ()),
                                (1, 1, ('sleeping',)), (1, 1, ('magic_immune',)),
                                (1, 1, ('hidden',)), (1, 1, ('structure',))):
    units = [Unit(100 + index) for index in range(allies)]
    units.extend(Unit(200 + index, owner=1) for index in range(enemies))
    if invalid:
        for name in invalid:
            if name == 'hidden':
                units[-1].visible = False
            else:
                setattr(units[-1], name, True)
    scenario.units = units
    before = scenario.counts['range_scans']
    result = scenario.call('ShieldTargetEngaged', 0, 0., 0.)
    scans = scenario.counts['range_scans'] - before
    expected = allies <= 1 and (enemies > 0 and not invalid)
    assert result == expected, (allies, enemies, invalid, result, expected)
    assert scans == 1, scans
print('PASS Lightning Shield neighborhood eligibility across mixed cases; one range scan per candidate')

# Compare actual old/new schedulers, preserving the same ProcessUnit visit rate.
for unit_count, stride in ((20, 2), (80, 4), (180, 6), (1200, 6)):
    rows = []
    for text in (old_source, source):
        state.clear()
        scenario = Scenario(text)
        scenario.compile('Main')
        if text == source:
            scenario.compile('CleanupState', 'ProcessQueued')
        scenario.units = [Unit(index + 1) for index in range(unit_count)]
        scenario.env['zzAIC_Seen'] = unit_count
        for tick in range(60):
            scenario.now = 100.0 + tick * .25
            scenario.call('Main')
        assert set(scenario.processed.values()) == {60 // stride}
        rows.append(scenario.counts)
    assert rows[0]['player_scans'] == 60
    assert rows[1]['player_scans'] == 60 // stride
    print(f'COMPARE scheduler {unit_count} units / 15s: enumerated {rows[0]["enumerated_units"]} -> {rows[1]["enumerated_units"]}; visits/unit unchanged at {60 // stride}')

# Fixed workload: 60 enemies clustered in range, no allies or sleeping targets.
# The old picker makes three inner enumerations per candidate, the new one one.
cluster_caster = Unit(9000, x=-300)
cluster_units = [Unit(index + 1, owner=1, x=index % 10 * 12) for index in range(60)]
for index, unit in enumerate(cluster_units):
    unit.y = index // 10 * 12
cluster_results = []
for text in (old_source, source):
    scenario = setup_aoe(text)
    scenario.units = cluster_units
    result = scenario.call('FindAoe', cluster_caster, 900., 220., 3, 2, 900., 0, *([0] if text == source else []))
    cluster_results.append((result, scenario.env['zzAIC_TargetX'], scenario.env['zzAIC_TargetY'], scenario.counts['range_scans']))
assert cluster_results[0][:3] == cluster_results[1][:3]
assert (cluster_results[0][3], cluster_results[1][3]) == (181, 3)
print('COMPARE clustered AOE / 60 candidates: range scans 181 -> 3; same selected point')

# Property-style equivalence checks with deterministic randomness and edge lives.
old_aoe = setup_aoe(old_source)
new_aoe = setup_aoe(source)
comparisons = 0
for seed in range(80):
    rng = random.Random(seed)
    units = []
    for index in range(45):
        unit = Unit(index + 1, owner=rng.choice((0, 1, 1, 2)), x=rng.uniform(-600, 600),
                    life=rng.choice((0., .404, .405, .406, 500.)))
        unit.y = rng.uniform(-600, 600)
        for attr in ('structure', 'flying', 'magic_immune', 'sleeping'):
            setattr(unit, attr, rng.random() < .15)
        unit.visible = rng.random() > .1
        unit.buffs['BNwm'] = int(rng.random() < .08)
        units.append(unit)
    caster = Unit(10000)
    for noff in (0, 1, 2):
        for allow_struct in (0, 1):
            for ground in (0, 1):
                for immune in (0, 1):
                    results = []
                    for scenario in (old_aoe, new_aoe):
                        scenario.units = units
                        scenario.env['zzAIC_EnumGround'] = ground
                        scenario.env['zzAIC_SkipImmune'] = immune
                        result = scenario.call('FindAoe', caster, 600., 220., 2 + seed % 2, noff,
                                               (0., 300., 600.)[seed % 3], allow_struct, *([0] if scenario is new_aoe else []))
                        results.append((result, scenario.env['zzAIC_TargetX'], scenario.env['zzAIC_TargetY']))
                    assert results[0] == results[1], (seed, noff, allow_struct, ground, immune, results)
                    comparisons += 1
print(f'PASS {comparisons} old/new AOE equivalence cases including sleep, visibility, immunity, air, structures and life boundaries')

# Exercise actual TryCast -> CastOne -> FindAoe when exactly one enemy is present.
# External ProcessUnit scheduling is held fixed at 0.5s to isolate retry savings.
for order, role, expected_new in (('shockwave', 1, 1200), ('sleep', 4, 3600)):
    search_counts = []
    for text in (old_source, source):
        state.clear()
        scenario = setup_aoe(text)
        scenario.compile('TryCast', 'CastOne', 'CastSuccess', 'DelayCast', 'CountEnemies')
        if text == source:
            scenario.compile('Ready', 'NoTarget', 'NearbyEnemies')
        casters = [Unit(1000 + index) for index in range(30)]
        scenario.units = [Unit(1, owner=1, x=150.)]
        for caster in casters:
            caster.buffs['Atest'] = 1
        scenario.env['zzAIC_TypeIndex'] = lambda unit, now:1
        save('types', 1, 11, 0)
        for array, value in dict(AbilValid=1, AbilId='Atest', AbilOrder=order, AbilRole=role,
                                 AbilRange=600., AbilArea=200., AbilCost=50).items():
            scenario.env['zzAIC_' + array][0] = value
        # Wrap only the expensive selector, preserving its actual implementation.
        selector = scenario.env['zzAIC_FindAoe']
        def counted_selector(*args):
            scenario.counts['selections'] += 1
            return selector(*args)
        scenario.env['zzAIC_FindAoe'] = counted_selector
        counter = scenario.env['zzAIC_CountEnemies']
        def counted_enemy_scan(*args):
            scenario.counts['enemy_counts'] += 1
            return counter(*args)
        scenario.env['zzAIC_CountEnemies'] = counted_enemy_scan
        for tick in range(120):
            scenario.now = 100. + tick * .5
            for caster in casters:
                scenario.env['zzAIC_NearCount'] = 0
                assert not scenario.call('TryCast', caster, caster.handle, scenario.now)
        metric = 'enemy_counts' if order == 'sleep' else 'selections'
        search_counts.append(scenario.counts[metric])
        if text == source and order == 'shockwave':
            # Retry expires at t+1.5; an appearing valid cluster is then reconsidered.
            caster = casters[0]
            retry_at = load('units', caster.handle, 3000)
            scenario.units.extend([Unit(2, owner=1, x=160.), Unit(3, owner=1, x=170.)])
            before = scenario.counts['selections']
            assert not scenario.call('TryCast', caster, caster.handle, retry_at - .01)
            assert scenario.counts['selections'] == before
            scenario.call('TryCast', caster, caster.handle, retry_at)
            assert scenario.counts['selections'] == before + 1
    if order == 'sleep':
        assert search_counts[0] == search_counts[1]
        print(f'PASS Sleep fresh enemy queries unchanged across 30 casters / 60s: {search_counts[0]} each')
    else:
        assert search_counts == [3600, expected_new], search_counts
        print(f'COMPARE no-target AOE / 30 casters / 60s: selections {search_counts[0]} -> {search_counts[1]}; target reconsidered at retry expiry')

# Ordinary units without a supported skill must skip nearby-enemy enumeration.
empty_skill_scans = []
for text in (old_source, source):
    state.clear()
    scenario = Scenario(text)
    scenario.compile('TryCast', 'CountEnemies')
    scenario.env['zzAIC_TypeIndex'] = lambda unit, now:0
    scenario.units = [Unit(1, owner=1, x=150.)]
    casters = [Unit(1000 + index) for index in range(30)]
    for tick in range(120):
        scenario.now = 100. + tick * .5
        for caster in casters:
            assert not scenario.call('TryCast', caster, caster.handle, scenario.now)
    empty_skill_scans.append(scenario.counts['range_scans'])
assert empty_skill_scans == [720, 0], empty_skill_scans
print('COMPARE unsupported units / 30 units / 60s: enemy range scans 720 -> 0')

# Attribute every dispel/devour enumeration and cover both devour paths.
for summons in (False, True):
    state.clear()
    scenario = Scenario(source)
    scenario.compile('CountBuffsOn', 'CountDebuffsOn', 'IsSpellImmune', 'HpPct',
                     'DevourValueRaw', 'DevourValue', 'PickDevourPoint', 'ScoreDispel', 'PickDispelPoint')
    caster = Unit(2000, x=-300.)
    enemies = [Unit(index + 1, owner=1, x=index * 5.) for index in range(30)]
    for unit in enemies:
        unit.summoned = summons
        unit.buffs['Bblo'] = 1
    scenario.units = [caster] + enemies
    for name, metric in (('PickDevourPoint', 'Devour'), ('PickDispelPoint', 'Dispel')):
        before = scenario.counts['range_scans']
        scenario.call(name, caster, 600., 200.)
        scans = scenario.counts['range_scans'] - before
        assert scenario.env['zzAIC_Stat' + metric] == scans
        print(f'PASS {name} summons={summons}: {scans} scans, diagnostic counter matches natives')

# New per-skill counters must count real dispatches, and waiting must count zero.
scenario = setup_aoe(source)
scenario.compile('CastOne', 'DelayCast')
scenario.units = []
caster = Unit(3000)
scenario.env['zzAIC_AbilRole'][0] = 1
scenario.env['zzAIC_AbilOrder'][0] = 'breathoffire'
scenario.env['zzAIC_AbilRange'][0] = 600.
scenario.env['zzAIC_AbilArea'][0] = 200.
assert scenario.call('CastOne', caster, 0, 100.) == 0
assert scenario.env['zzAIC_StatAoe'][0] == 1
save('units', caster.handle, 1000, 102.)
assert scenario.call('CastOne', caster, 0, 101.) == 2
assert scenario.env['zzAIC_StatAoe'][0] == 1
print('PASS point-picker counts exclude pending confirmations')

# All dedicated role-1 branches count the invoked picker; capped traps do not.
for order, flag, picker in (
    ('silence', None, 'PickSilencePoint'),
    ('disenchant', 'Dispel', 'PickDispelPoint'),
    ('cloud', 'Cloud', 'PickCloudPoint'),
    ('devourmagic', 'Devour', 'PickDevourPoint'),
    ('stasistrap', 'Trap', 'FindAoe'),
):
    state.clear()
    scenario = Scenario(source)
    scenario.compile('CastOne')
    scenario.env['zzAIC_AbilRole'][0] = 1
    scenario.env['zzAIC_AbilOrder'][0] = order
    if flag:
        scenario.env['zzAIC_Abil' + flag][0] = 1
    scenario.env['zzAIC_CountSummonType'] = lambda *args:0
    invocations = []
    scenario.env['zzAIC_' + picker] = lambda *args:invocations.append(args) or False
    assert scenario.call('CastOne', caster, 0, 100.) == 0
    assert len(invocations) == scenario.env['zzAIC_StatAoe'][0] == 1
    if flag == 'Trap':
        scenario.env['zzAIC_CountSummonType'] = lambda *args:1
        assert scenario.call('CastOne', caster, 0, 100.) == 0
        assert len(invocations) == scenario.env['zzAIC_StatAoe'][0] == 1
scenario.compile('NoTarget')
scenario.env['zzAIC_AbilOrder'][0] = 'sleep'
scenario.call('NoTarget', caster.handle, 0, 100.)
assert scenario.env['zzAIC_StatMiss'] == 1 and scenario.env['zzAIC_StatNoTarget'] == 0
assert not has('units', caster.handle, 3000)
print('PASS dedicated point-picker attribution, capped traps and Sleep miss counting without retry')

# Interval rates use elapsed time, snapshot rare per-skill calls, and reset once.
scenario = Scenario(source)
scenario.compile('Main', 'CleanupState', 'ProcessQueued')
scenario.env['zzAIC_AbilCount'] = 287
scenario.env['zzAIC_StatTime'] = 100.
scenario.now = 105.25
for metric in ('Filter', 'Eval', 'Cast', 'Enum', 'Scan', 'NoTarget', 'Process', 'Try', 'Miss', 'Dispel', 'Devour'):
    scenario.env['zzAIC_Stat' + metric] = 105
scenario.env['zzAIC_StatAoe'][286] = 1
scenario.call('Main')
for metric in ('Filter', 'Eval', 'Cast', 'Enum', 'Scan', 'NoTarget', 'Process', 'Try', 'Miss', 'Dispel', 'Devour'):
    assert scenario.env['zzAIC_Rate' + metric] == 20, metric
assert scenario.env['zzAIC_StatWindow'] == 5.25
assert scenario.env['zzAIC_LastAoe'][286] == 1 and scenario.env['zzAIC_StatAoe'][286] == 0
scenario.now += .25
scenario.call('Main')
assert scenario.env['zzAIC_LastAoe'][286] == 1
print('PASS elapsed-time rates, interval reset, rare ability calls and last-tick reset')

# Removed-unit cleanup runs on odd phases, without changing its budget.
scenario = Scenario(source)
scenario.compile('Main', 'CleanupState', 'ProcessQueued', 'TrackState')
tracked = [Unit(index + 1) for index in range(40)]
for unit in tracked:
    scenario.call('TrackState', unit)
    unit.type = 0
scenario.units = []
scenario.now = 0.25
scenario.call('Main')
assert scenario.env['zzAIC_StateCount'] == 40
scenario.now += 0.25
scenario.call('Main')
assert scenario.env['zzAIC_StateCount'] == 24
scenario.now += 0.25
scenario.call('Main')
assert scenario.env['zzAIC_StateCount'] == 24
scenario.now += 0.25
scenario.call('Main')
assert scenario.env['zzAIC_StateCount'] == 8
for count, stride in ((20, 2), (80, 4), (180, 6)):
    schedule = Scenario(source)
    schedule.compile('Main', 'ProcessQueued')
    schedule.units = [Unit(index + 1) for index in range(count)]
    schedule.env['zzAIC_Seen'] = count
    phases = []
    schedule.env['zzAIC_CleanupState'] = lambda:phases.append(schedule.env['zzAIC_BatchPhase'])
    for _ in range(12):
        previous_scans = schedule.counts['player_scans']
        previous_cleanups = len(phases)
        schedule.now += .25
        schedule.call('Main')
        assert not (schedule.counts['player_scans'] > previous_scans and len(phases) > previous_cleanups)
    assert phases == list(range(1, stride, 2)) * (12 // stride), phases
print('PASS cleanup stays off snapshot ticks across all strides and retains the 16-entry bound')

# Long-run churn: each cleanup examines at most 16 entries, retaining corpses.
state.clear()
scenario = Scenario(source)
scenario.compile('TrackState', 'CleanupState')
retained = [Unit(20001, life=0.), Unit(20002, hero=True, life=0.)]
removed = [Unit(index + 1) for index in range(10000)]
for unit in retained + removed:
    scenario.call('TrackState', unit)
for unit in removed:
    unit.type = 0
for tick in range(700):
    before = scenario.env['zzAIC_StateCount']
    scenario.call('CleanupState')
    assert 0 <= before - scenario.env['zzAIC_StateCount'] <= 16
assert scenario.env['zzAIC_StateCount'] == 2
assert {key[1] for key in state} == {unit.handle for unit in retained}
print('PASS 10,000 removed-unit records reclaimed in bounded passes; two revivable corpses preserved')

# Compare both score-bound shortcuts against visiting every center under the current rules.
exhaustive = source.replace('if upper < 200 then', 'if false then').replace('exitwhen bn >= upper', 'exitwhen false')
pickers = [Scenario(version) for version in (exhaustive, source)]
for sim in pickers:
    sim.compile('CountBuffsOn', 'CountDebuffsOn', 'ScoreDispel', 'PickDispelPoint')
for seed in range(64):
    rng = random.Random(seed)
    caster = Unit(601, life=200 if seed % 2 else 700)
    units = [caster]
    for index in range(40):
        unit = Unit(index + 1, owner=rng.randrange(3), x=rng.uniform(-900, 900))
        unit.y = rng.uniform(-400, 400)
        unit.summoned = seed % 3 == 0 and rng.random() < .25
        unit.magic_immune = rng.random() < .25
        unit.sleeping = rng.random() < .1
        for buff in ('Bblo', 'Binv', 'Bslo', 'Bcri'):
            unit.buffs[buff] = int(seed % 5 != 0 and rng.random() < .15)
        units.append(unit)
    results = []
    for sim in pickers:
        sim.units = units
        chosen = sim.call('PickDispelPoint', caster, 600., 220.)
        results.append((sim.env['zzAIC_TargetX'], sim.env['zzAIC_TargetY']) if chosen else None)
    assert results[0] == results[1], (seed, results)
print('PASS 64 mixed dispel layouts against exhaustive search')
ally = Unit(2, x=450.)
ally.buffs['Bcri'] = 1
sim.units = [ally]
assert sim.call('PickDispelPoint', Unit(1), 500., 200.)
ally.buffs = {'Bslo': 1}
assert not sim.call('PickDispelPoint', Unit(1), 500., 200.)
second = Unit(3, x=470.)
second.buffs = {'Bslo': 1}
sim.units.append(second)
assert sim.call('PickDispelPoint', Unit(1), 500., 200.)
second.buffs['BUfa'] = 1
assert not sim.call('PickDispelPoint', Unit(1), 500., 200.)

# A friendly debuff is a useful Devour anchor even when every enemy is out of range.
scenario = Scenario(source)
scenario.compile('IsSpellImmune', 'HpPct', 'DevourValueRaw', 'DevourValue', 'PickDevourPoint')
caster, ally = Unit(1), Unit(2, x=420.)
ally.buffs['BNht'] = 1
scenario.units = [caster, ally]
assert scenario.call('PickDevourPoint', caster, 600., 200.)
assert scenario.env['zzAIC_TargetX'] == ally.x
ally.buffs = {'BUfa': 1}
assert not scenario.call('PickDevourPoint', caster, 600., 200.)
ally.owner = 1
assert scenario.call('PickDevourPoint', caster, 600., 200.)
ally.life = 0.
assert not scenario.call('PickDevourPoint', caster, 600., 200.)

# An accepted point blocks the next near-identical one, but leaves another cluster available.
scenario.compile('CastOne')
scenario.env.update(zzAIC_DoPoint=lambda *args:False, zzAIC_DryRun=False)
for field,value in [('Role',1),('Devour',1),('Range',600.),('Area',200.)]:
    scenario.env['zzAIC_Abil'+field][0] = value
ally.life = 500.
assert scenario.call('CastOne', caster, 0, scenario.now) == -1
assert not scenario.env['zzAIC_DevourUntil'][0]
scenario.env['zzAIC_DoPoint'] = lambda *args:True
assert scenario.call('CastOne', caster, 0, scenario.now) == 1
assert not scenario.call('PickDevourPoint', caster, 600., 200.)
other = Unit(3, owner=1, x=-400.)
other.buffs['BUfa'] = 1
scenario.units.append(other)
assert scenario.call('PickDevourPoint', caster, 600., 200.) and scenario.env['zzAIC_TargetX'] == other.x
scenario.units.remove(other)
scenario.now += .75
assert scenario.call('PickDevourPoint', caster, 600., 200.)

# A controlled ally competes with an equally dispellable enemy buff; switching
# out the control must immediately return the tie to the original candidate.
scenario.units = [caster, other, ally]
ally.owner = 0
for debuff in ('BUsl','BOhx','Bply','BNso','BNsi'):
    ally.buffs = {debuff: 1}
    assert scenario.call('PickDevourPoint', caster, 600., 200.) and scenario.env['zzAIC_TargetX'] == ally.x
ally.buffs = {'BNht': 1}
assert scenario.call('PickDevourPoint', caster, 600., 200.) and scenario.env['zzAIC_TargetX'] == other.x
print('PASS Devour prioritizes removable ally control over an otherwise equal target')

# Memoization is scoped to one picker call and must not change its chosen point.
uncached_source = re.sub(
    r'function zzAIC_DevourValue takes unit t, player p, integer recovery returns integer\n.*?endfunction',
    'function zzAIC_DevourValue takes unit t, player p, integer recovery returns integer\n'
    '    return zzAIC_DevourValueRaw(t, p, recovery)\nendfunction',
    source,
    count=1,
    flags=re.S,
)
scenarios = [Scenario(version) for version in (source, uncached_source)]
results = []
for sim in scenarios:
    sim.compile('IsSpellImmune', 'HpPct', 'DevourValueRaw', 'DevourValue', 'PickDevourPoint')
    caster = Unit(9000, x=-300.)
    targets = [Unit(index + 1, owner=1, x=index * 5.) for index in range(30)]
    for target in targets:
        target.buffs['Bblo'] = 1
    sim.units = [caster] + targets
    selected = sim.call('PickDevourPoint', caster, 600., 200.)
    results.append((selected, sim.env['zzAIC_TargetX'], sim.env['zzAIC_TargetY']))
assert results[0] == results[1], results
cached_queries = scenarios[0].counts['buff_queries']
uncached_queries = scenarios[1].counts['buff_queries']
assert cached_queries <= 2 * len(scenarios[0].units), (cached_queries, len(scenarios[0].units))
assert cached_queries < uncached_queries, (cached_queries, uncached_queries)
print(f'COMPARE Devour buff queries / 30 clustered targets: {uncached_queries} -> {cached_queries}; selected point unchanged')

# Test real dispatch paths rather than just looking for corrected table fields.
scenario = Scenario(source)
scenario.compile('CastOne', 'PickEnemy', 'PickCoil', 'Expired', 'CastSuccess', 'DelayCast', 'HpPct',
                 'TypeIndex', 'TryRestore', 'ReissueRecord', 'NearbyEnemies', 'CountEnemies')
state.clear()
caster = Unit(12345)
living = Unit(2, owner=1, x=50., life=400.)
undead = Unit(3, owner=1, x=80., life=10., undead=True)
scenario.units = [caster, undead, living]
orders = []
scenario.env.update(zzAIC_Reserve=lambda *args:None,
                    zzAIC_DoTarget=lambda u, i, t:orders.append(t) or True,
                    zzAIC_DoImmediate=lambda u, i:orders.append(i) or True)
scenario.env['zzAIC_AbilRange'][0] = 600.
scenario.env['zzAIC_AbilOrder'][0] = 'deathcoil'
assert scenario.call('CastOne', caster, 0, 100.) == 1 and orders == [living]
scenario.env['zzAIC_AbilOrder'][0] = 'controlmagic'
assert scenario.call('CastOne', caster, 0, 100.) == 0
living.summoned = True
assert scenario.call('CastOne', caster, 0, 100.) == 1 and orders[-1] is living
scenario.env['zzAIC_AbilRole'][0] = 5
scenario.env['zzAIC_AbilArea'][0] = 200.
assert scenario.call('CastOne', caster, 0, 100.) == 1 and orders[-1] == 0
print('PASS immediate dispatch, living enemy Death Coil and summoned enemy Control Magic')

# Catalogued manual/passive entries must not enter the type list.
abilities = json.loads((root / 'abilities.json').read_text(encoding='utf-8'))
for row in abilities:
    i = row['i']
    for suffix, key in (('AbilRole', 'role'), ('AbilId', 'id'), ('AbilKind', 'kind')):
        scenario.env['zzAIC_' + suffix][i] = row[key]
    if row['order'] in ('spellshield', 'darksummoning', 'forceofnature'):
        caster.buffs[row['id']] = 1
    if row['order'] == 'waterelemental':
        assert row['kind'] == 2
scenario.env['zzAIC_AbilCount'] = len(abilities)
assert scenario.call('TypeIndex', caster, 110.) == 0

# Idle unit resumes attack-move exactly once; a newer or already-active
# command, a stale manual spell or a long channel must never be interrupted.
id = caster.handle
scenario.env['zzAIC_OID_ATTACK'] = 851983
for current, recorded, version, elapsed, expected in (
    (0, 851983, 1, 1., [851983]), (851983, 851983, 1, 1., []),
    (0, 999999, 1, 1., []), (0, 851983, 2, 1., []), (852089, 851983, 1, 9., []),
):
    orders.clear()
    scenario.env['GetUnitCurrentOrder'] = lambda u:current
    scenario.env['IssuePointOrderById'] = lambda u, oid, x, y:orders.append(oid) or True
    for key, value in ((0, version), (1, 1), (2, recorded), (10, 1), (11, 1), (12, 852089), (20, 100.)):
        save('units', id, key, value)
    scenario.call('TryRestore', caster, id, 100. + elapsed)
    assert orders == expected and load('units', id, 10) == 0
print('PASS type-index dispatch and movement/long-channel/non-replay regressions')
scenario.compile('EnemyEligible', 'ShieldTargetEngaged', 'PickShieldTarget')
caster.x = -250.
flying = Unit(700, x=40.)
flying.flying = True
scenario.units = [caster, flying, living]
assert scenario.call('PickShieldTarget', caster, 600.) is None
flying.flying = False
assert scenario.call('PickShieldTarget', caster, 600.) is flying
for row in abilities:
    if row['order'] == 'waterelemental':
        orders.clear()
        assert scenario.call('CastOne', caster, row['i'], 100.) == 1 and orders == [row['i']]
print('PASS Lightning Shield ground target and Water Elemental immediate order')

# 10 simulated minutes, not engine time: two casters act in the same processing
# slice. Alternate crisis/no crisis, and include illegal decoys every round.
scenario = Scenario(source)
scenario.compile('CastOne', 'PickCoil', 'PickHeal', 'HasBuff', 'HpPct', 'Expired',
                 'Reserve', 'ReserveHeal', 'TrackState', 'CleanupState', 'Ready')
state.clear()
ability_rows = {row['id']:row for row in data}
assert ability_rows['AUdc']['self'] == 0 and ability_rows['ACdc']['self'] == 0
holy = next(r for r in data if r['order'] == 'holybolt')
assert holy['self'] == 0 and ability_rows['Arej']['self'] == 1
for i, (order, aid, role) in enumerate((('deathcoil', 'AUdc', 0), ('rejuvenation', 'Arej', 2), ('holybolt', holy['id'], 2))):
    for array, value in dict(AbilId=aid, AbilOrder=order, AbilRole=role, AbilRange=600.,
                             AbilHoly=int(i==2), AbilSelf=int(i==1)).items():
        scenario.env['zzAIC_' + array][i] = value
caster1, caster2 = Unit(31), Unit(32)
patient, backup = Unit(40, undead=True), Unit(41, undead=True)
living = Unit(42, owner=1, life=200.)
mechanical, ancient, asleep = [Unit(i, undead=True, life=20.) for i in (43,44,45)]
mechanical.mechanical = True
ancient.ancient = True
asleep.sleeping = True
for unit in (caster1, caster2): unit.life=unit.maxlife
scenario.units = [caster1, caster2, mechanical, ancient, asleep, patient, backup, living]
selected = []
scenario.env['zzAIC_DoTarget'] = lambda u, i, t:selected.append(t) or True
for second in range(0, 600, 3):
    now = 100. + second
    scenario.now = now
    crisis = second % 6 == 0
    patient.life, backup.life = (200., 500.) if crisis else (850., 900.)
    before = scenario.counts['range_scans']
    assert scenario.call('CastOne', caster1, 0, now) == 1
    assert selected[-1] is (patient if crisis else living)
    assert scenario.call('CastOne', caster2, 0, now) == (1 if crisis else 0)
    if crisis:
        assert selected[-1] is backup
        assert load('units', patient.handle, 200) == 0  # no attack reservation from a heal
        assert scenario.call('PickCoil', caster1, 0, now+.59) is living
        assert scenario.call('PickCoil', caster1, 0, now+.60) is patient
    assert scenario.counts['range_scans'] - before == (4 if crisis else 2)
print('PASS 600 simulated seconds / 400 Death Coil attempts: 200 crisis heals, 100 attacks, 100 reserved-enemy skips')
scenario.now += 3.
patient.life = 100.
backup.life = 400.
scenario.units = [caster1, caster2, mechanical, patient, backup]
assert scenario.call('CastOne', caster1, 1, scenario.now) == 1 and selected[-1] is patient
assert scenario.call('CastOne', caster2, 1, scenario.now) == 1 and selected[-1] is backup
scenario.now += 1.
scenario.env['zzAIC_DoTarget'] = lambda *args:False
assert scenario.call('CastOne', caster1, 1, scenario.now) == -1
assert load('units', patient.handle, 201) < scenario.now
caster1.life = 50.
scenario.units = [caster1, mechanical, ancient, patient]
assert scenario.call('PickHeal', caster1, 2) is None
print('PASS shared heal reservations, rejected casts, Holy Light notself and organic targets')

# Full-table coverage: run the generated initializer (including campaign flags)
# and actual JASS decision / dispatch functions. Only engine natives are mocked.
def catalog_scenario(version):
    sim = Scenario(version)
    generated = (root / 'Blizzard_patched.j').read_text(encoding='utf-8')
    sim.orders = []
    sim.accept = True
    def record(kind):
        def issue(unit, order, *target):
            sim.orders.append((kind, order, target))
            return sim.accept
        return issue
    for kind in ('Target', 'Point', 'Immediate'):
        for suffix in ('', 'ById'):
            sim.env['Issue' + kind + 'Order' + suffix] = record(kind)
    sim.env.update(OrderId=lambda name:1, I2S=str, GetUnitLevel=lambda unit:7,
                   GetUnitCurrentOrder=lambda unit:851983, zzAIC_DryRun=False)
    compile_jass('zzAIC_BuildTable', sim.env, generated)
    sim.call('BuildTable')
    todo = ['TryCast', 'ImmolationUpdate']
    seen = set()
    while todo:
        name = todo.pop()
        if name in seen:
            continue
        seen.add(name)
        sim.compile(name)
        todo.extend(re.findall(r'\bzzAIC_(\w+)\(', body('zzAIC_' + name, version)))
    return sim


def reset_case(sim, row):
    state.clear()
    sim.orders.clear()
    sim.accept = True
    sim.now = 100.
    sim.env['zzAIC_StateHead'] = sim.env['zzAIC_StateCount'] = sim.env['zzAIC_StateCursor'] = 0
    caster = Unit(10000, life=240.)
    caster.buffs[row['id']] = 1
    caster.mana = 1000.
    sim.units = [caster]
    return caster


def decide(sim, caster, advance=0.):
    sim.now += advance
    sim.env['zzAIC_NearCount'] = 0  # ProcessUnit resets the per-unit scratch cache
    return sim.call('TryCast', caster, caster.handle, sim.now)


sim = catalog_scenario(source)
assert sim.env['zzAIC_AbilCount'] == len(data)
# Exercise the split through the normal dispatcher. A pending cast of the same
# family should not consume another family's opportunity on the same target.
chain = next(row for row in data if row['id'] == 'ACcl')
burn = next(row for row in data if row['id'] == 'Ambb')
for first, second in ((chain, burn), (burn, chain)):
    lead = reset_case(sim, first)
    same, follow = Unit(10001), Unit(10002)
    same.buffs[first['id']] = follow.buffs[second['id']] = 1
    same.type, follow.type = 2, 3
    target = Unit(99, owner=1, x=75., life=100.)
    sim.units.extend([same, follow, target])
    sim.accept = False
    assert not decide(sim, lead)
    sim.accept = True
    assert decide(sim, same) and sim.orders[-1][2] == (target,)
    third = Unit(10003); third.type = 2; third.buffs[first['id']] = 1
    assert not sim.call('CastOne', third, first['i'], sim.now)
    assert decide(sim, follow) and sim.orders[-1][2] == (target,)
    sim.now += 0.61
    sim.call('Reserve', target, sim.now)
    assert not sim.call('CastOne', third, first['i'], sim.now)
    sim.now += 2.01
    assert sim.call('CastOne', third, first['i'], sim.now) == 1
print('PASS cross-skill focus, same-family holdoff, rejection, expiry and shared control lock')

# At equal drain caps prefer the wounded caster, even against excess blue mana.
for aid, level, cap in [('Ambb', 1, 100), ('AEmb', 1, 50), ('AEmb', 3, 150)]:
    row = next(row for row in data if row['id'] == aid)
    caster = reset_case(sim, row)
    caster.buffs[aid] = level
    wounded = Unit(41, owner=1, x=100., life=150.)
    healthy = Unit(42, owner=1, x=100., life=400.)
    healthy.mana, wounded.mana = 500., cap
    sim.units.extend([healthy, wounded])
    assert sim.env['zzAIC_BurnCap'][3*row['i']+level-1] == cap
    assert decide(sim, caster) and sim.orders[-1][2] == (wounded,)
    caster = reset_case(sim, row)
    wounded.life, wounded.mana = 20., 32.
    sim.units.append(wounded)
    assert decide(sim, caster) and sim.orders[-1][2] == (wounded,)

row = next(row for row in data if row['id'] == 'ACbc')
caster = reset_case(sim, row)
sim.units.extend(Unit(i, owner=1, x=200.+i, life=900.) for i in (1,2,3))
assert decide(sim, caster) and sim.orders[-1][:2] == ('Point','breathoffire')
print('PASS per-level Mana Burn cap, low-mana finisher and immediate Breath of Fire')
# Round 10: the cheap preference must fall through if the preferred skill has no target.
chain = next(r for r in data if r['id'] == 'ACcl')
armor = next(r for r in data if r['id'] == 'ACfa')
devour = next(r for r in data if r['id'] == 'Advm')
howl_row = next(r for r in data if r['id'] == 'Acht')
caster = reset_case(sim, armor)
caster.buffs[chain['id']] = 1
caster.life, caster.mana = 900., 150.
sim.units.append(Unit(10, owner=1, x=100.))
assert decide(sim, caster) and sim.orders[-1][1] == 'chainlightning'
assert len(sim.orders) == 1
caster = reset_case(sim, devour)
caster.buffs[howl_row['id']] = 1
caster.life, caster.mana = 900., 150.
for h in range(1,4):
    enemy = Unit(h, owner=1, x=80.)
    enemy.melee_attacker = True
    sim.units.append(enemy)
assert decide(sim, caster) and sim.orders[-1][1] == howl_row['oid']
print('PASS cheap no-target fallback to an affordable offensive or defensive skill')

# Armor only protects a recently attacked ally. Optional armor preserves one direct spell.
for mana, health, recent, expected in [(159.,600.,True,0), (160.,600.,True,1),
                                       (40.,400.,True,1), (40.,450.,True,0),
                                       (300.,600.,False,0)]:
    caster = reset_case(sim, armor)
    caster.buffs[chain['id']] = 1
    caster.life, caster.mana = 900., mana
    patient = Unit(55, life=health)
    patient.melee_attacker = True
    sim.units.extend([patient, Unit(56, owner=1, x=100.)])
    sim.call('TrackState', patient)
    if recent:
        save('units', patient.handle, 87, sim.now)
    scans = sim.counts['range_scans']
    assert sim.call('CastOne', caster, armor['i'], sim.now) == expected, (mana,health,recent)
    # Existing near-enemy query + one ally selector, never a per-ally threat scan.
    assert sim.counts['range_scans'] - scans <= 2
    if expected:
        assert sim.orders[-1][2] == (patient,)
        assert sim.call('CastOne', caster, armor['i'], sim.now) == 0
        sim.now += .76
        patient.buffs['BUfa'] = 1
        assert sim.call('CastOne', caster, armor['i'], sim.now) == 0

caster = reset_case(sim, armor)
patient = Unit(57, life=800.)
sim.units.extend([patient, Unit(56, owner=1, x=100.)])
sim.call('TrackState', patient)
save('units', patient.handle, 87, sim.now - 4.)
assert sim.call('CastOne', caster, armor['i'], sim.now) == 0
save('units', patient.handle, 87, sim.now - 3.99)
assert sim.call('CastOne', caster, armor['i'], sim.now) == 1
# A high-scoring healthy hero must not hide a valid emergency patient.
caster = reset_case(sim, armor)
caster.buffs[chain['id']] = 1
caster.life, caster.mana = 900., 100.
patient = Unit(58, life=400.)
healthy = Unit(59, hero=True, life=1000.)
healthy.melee_attacker = True
sim.units.extend([healthy, patient, Unit(56, owner=1, x=100.)])
for ally in (healthy, patient):
    sim.call('TrackState', ally)
    save('units', ally.handle, 87, sim.now)
assert sim.call('CastOne', caster, armor['i'], sim.now) == 1
assert sim.orders[-1][2] == (patient,)
# An absent timestamp must remain absent during the first four game seconds.
caster = reset_case(sim, armor)
sim.now = 1.
patient = Unit(58, life=800.)
sim.units.extend([patient, Unit(56, owner=1, x=100.)])
assert sim.call('CastOne', caster, armor['i'], sim.now) == 0
sim.call('TrackState', patient)
save('units', patient.handle, 87, 0.)
assert sim.call('CastOne', caster, armor['i'], sim.now) == 1
print('PASS armor threat expiry, exact mana boundaries, crisis exception and reservation/buff deduplication')

# Attack intent records no damage and does not issue orders or enumerate units.
sim.compile('OnAttacked')
caster = reset_case(sim, armor)
attacker = Unit(61, owner=1)
sim.env.update(GetTriggerUnit=lambda:caster, GetAttacker=lambda:attacker, zzAIC_ThreatPlayer=0)
before_scans = sim.counts['range_scans']
sim.call('OnAttacked')
assert load('units',caster.handle,87) == sim.now
for online, owner, attacker_owner, structure in [(True,0,1,False), (False,1,0,False),
                                               (False,0,0,False), (False,0,1,True)]:
    state.clear()
    sim.env['zzAIC_Online'] = online
    caster.owner, attacker.owner, caster.structure = owner, attacker_owner, structure
    sim.call('OnAttacked')
    assert load('units',caster.handle,87) == 0
assert sim.counts['range_scans'] == before_scans and not sim.orders
sim.env['zzAIC_Online'] = False
caster.owner, attacker.owner, caster.structure = 2, 1, False
saved_ally = sim.env['IsUnitAlly']
saved_enemy = sim.env['IsUnitEnemy']
sim.env['IsUnitAlly'] = lambda u,p: u.owner in (0,2) and p == 0
sim.env['IsUnitEnemy'] = lambda u,p: u.owner == 1 and p in (0,2)
sim.call('OnAttacked')
assert load('units',caster.handle,87) == sim.now
assert sim.counts['range_scans'] == before_scans and not sim.orders
sim.env['IsUnitAlly'], sim.env['IsUnitEnemy'] = saved_ally, saved_enemy
print('PASS attack-intent telemetry online/ownership/alliance/structure gates with zero range queries')

# Berserk keeps an HP snapshot in key 84. Attack intent must have its own key.
sim.compile('BerserkUpdate')
caster = reset_case(sim, armor)
patient = Unit(62, life=800.)
patient.buffs.update(Absk=1, Bbsk=1)
attacker = Unit(63, owner=1, x=100.)
sim.units.extend([patient, attacker])
sim.env.update(GetTriggerUnit=lambda:patient, GetAttacker=lambda:attacker, zzAIC_ThreatPlayer=0)
sim.call('TrackState', patient)
save('units', patient.handle, 84, 900.)
sim.call('OnAttacked')
assert load('units', patient.handle, 84) == 900.
assert load('units', patient.handle, 87) == sim.now
sim.call('BerserkUpdate', patient, patient.handle, sim.now)
assert load('units', patient.handle, 84) == 800.
assert load('units', patient.handle, 85) == sim.now
assert load('units', patient.handle, 87) == sim.now
assert sim.call('CastOne', caster, armor['i'], sim.now) == 1
sim.now += 4.01
assert sim.call('CastOne', caster, armor['i'], sim.now) == 0
assert load('units', patient.handle, 84) == 800.
assert len(sim.orders) == 1
print('PASS Berserk HP snapshot and armor threat time remain independent on the same unit')

# Shared Howl protection expires after the cast-animation window, not four seconds.
caster = reset_case(sim, howl_row)
foes = [Unit(h, owner=1, x=80.) for h in (1,2)]
for foe in foes: foe.melee_attacker = True
sim.units.extend(foes)
assert sim.call('CastOne', caster, howl_row['i'], sim.now) == 1
assert sim.call('CastOne', caster, howl_row['i'], sim.now+.74) == 0
# Buff persists past the reservation, so the caster must still hold fire.
for foe in foes: foe.buffs['BNht'] = 1
assert sim.call('CastOne', caster, howl_row['i'], sim.now+.76) == 0
for foe in foes: foe.buffs.clear()
assert sim.call('CastOne', caster, howl_row['i'], sim.now+.76) == 1
print('PASS Howl same-slice deduplication, actual-buff coverage and early-cleanse response')

damage_orders = set('chainlightning deathcoil fingerofdeath firebolt forkedlightning frostnova manaburn thunderbolt blizzard breathoffire breathoffrost carrionswarm clusterrockets flamestrike impale monsoon rainofchaos rainoffire shockwave acidbomb entanglingroots shadowstrike soulburn fanofknives stomp thunderclap aerialshackles'.split())
for row in data:
    i, order = row['i'], row['order']
    caster = reset_case(sim, row)
    # Nothing in this world except the caster: an expired combat hint cannot
    # make TryCast find a fight. A never-held spell and a cooldown are ineligible.
    assert not decide(sim, caster) and not sim.orders, row
    caster.buffs.clear()
    assert not sim.call('Ready', caster, caster.handle, i, 1000, sim.now)
    caster.buffs[row['id']] = 1
    save('units', caster.handle, 2000 + i, sim.now + 1.)
    assert not sim.call('Ready', caster, caster.handle, i, 1000, sim.now)
    if row['cost']:
        assert not sim.call('Ready', caster, caster.handle, i, row['cost'] - 1, sim.now + 2.)
    assert sim.call('Ready', caster, caster.handle, i, 1000, sim.now + 2.) == (row['role'] != 10)
    # Deliberately create legal targets for specialized policies rather than
    # count dispatch to a stub selector as a successful test.
    distance = 420. if order == 'rainoffire' else 210. if row['role'] == 1 else 80.
    if row['noff'] and row['role'] == 1:
        distance = max(distance, row['area'] + 8.)
    enemies = [Unit(n + 1, owner=1, x=distance + n, life=1400.) for n in range(5)]
    for enemy in enemies:
        if row['role'] == 8:
            enemy.melee_attacker = True
        enemy.maxlife = 1600.
        enemy.summoned = True
        enemy.buffs.update(Bblo=1, Binf=1)
    enemies[-1].flying = True
    allies = [Unit(21, x=-310., life=200.), Unit(22, x=-300., life=0.)]
    allies[0].buffs.update(Bcri=1, Bslo=1)
    if order in ('unholyfrenzy', 'spiritlink'):
        allies[0].life = 800.
    if order == 'lightningshield':
        allies[0].x = 240.
    if order == 'roar':
        allies[0].x = 10.
    if order == 'cloud':
        enemies[-1].structure = True
    if order == 'frostarmor':
        sim.call('TrackState', allies[0])
        save('units', allies[0].handle, 87, sim.now + 2.)
    sim.units.extend(enemies + allies)
    decide(sim, caster, 3.)
    if not sim.orders:
        decide(sim, caster, 1.5)  # delayed AOE / shackle / resurrection
    if row['role'] == 10 or order == 'immolation':
        assert not sim.orders, row
        if order == 'immolation':
            sim.call('ImmolationUpdate', caster, caster.handle)
            assert sim.orders == [('Immediate', 'immolation', ())], row
        continue
    assert len(sim.orders) == 1, (row, sim.orders)
    kind, token, target = sim.orders[0]
    assert kind == ('Target', 'Point', 'Immediate')[row['kind']] and token == (row['oid'] or order), (row, sim.orders)
    if kind == 'Target':
        if order == 'ancestralspirit':
            assert target == (allies[1],)
        elif row['role'] in (2, 3):
            assert target[0].owner == 0 and target[0].life > 0., row
        else:
            assert target[0] in enemies, row
    elif kind == 'Point' and row['role'] == 1:
        candidates = sim.units if order in ('disenchant', 'devourmagic') else enemies
        assert target in [(unit.x, unit.y) for unit in candidates if unit.life > 0.], row
    if order in damage_orders:
        for invalid in ('corpse', 'sleeping', 'immune', 'far'):
            caster = reset_case(sim, row)
            for enemy in enemies:
                enemy.life = 0. if invalid == 'corpse' else 1400.
                enemy.sleeping = invalid == 'sleeping'
                enemy.magic_immune = invalid == 'immune'
                enemy.x = 2000. if invalid == 'far' else distance
            sim.units.extend(enemies)
            # Force a fresh positive combat hint so the selector itself is tested.
            save('units', caster.handle, 502, sim.now)
            save('units', caster.handle, 503, 5)
            decide(sim, caster)
            decide(sim, caster, 1.5)
            if invalid == 'immune' and order == 'aerialshackles':
                assert sim.orders and sim.orders[0][2] == (enemies[-1],), row
            else:
                assert not sim.orders, (row, invalid, sim.orders)
print(f'PASS full table: {len(data)} variants / {len(set(r["order"] for r in data))} orders; {sum(r["order"] in damage_orders for r in data)} offensive variants x 4 invalid scenes')

# Reproduce the reported sequence rather than merely checking a death predicate.
# A fresh caster arrives while the 900-radius combat hint still says enemies.
prior = subprocess.check_output(['git', 'show', 'a664ffb:_aicast/zz_lib.j'], text=True, encoding='utf-8')
old_sim = catalog_scenario(prior)
for row in (r for r in data if r['order'] == 'howlofterror'):
    for model in (old_sim, sim):
        for condition in ('zero', 'dead_flag', 'hidden', 'removed', 'buffed', 'far', 'sleep', 'immune', 'one', 'two'):
            caster = reset_case(model, row)
            foes = [Unit(h, owner=1, x=60.) for h in (771, 772)]
            for foe in foes:
                foe.melee_attacker = True
            model.units.extend(foes)
            assert decide(model, caster)
            model.now += 4.
            for foe in foes:
                if condition == 'zero': foe.life = 0.
                if condition == 'dead_flag': foe.dead = True
                if condition == 'hidden': foe.hidden = True
                if condition == 'removed': foe.type = 0
                if condition == 'buffed': foe.buffs['BNht'] = 1
                if condition == 'far': foe.x = row['area'] + 30.
                if condition == 'sleep': foe.sleeping = True
                if condition == 'immune': foe.magic_immune = True
            if condition == 'one': foes[1].life = 0.
            for handle in range(10001, 10005):
                passer = Unit(handle)
                passer.buffs[row['id']] = 1
                save('units', handle, 502, model.now)
                save('units', handle, 503, 2)
                cast = decide(model, passer)
                assert cast == (condition == 'two' and (model is old_sim or handle == 10001) or model is old_sim and condition in ('dead_flag', 'hidden')), (row, condition)
print('PASS howl: 4 variants, 10 scenes, four successive passers, previous and current selectors')

# Target identity, coverage fraction, mana threshold and failed-order rollback.
row = next(r for r in data if r['id'] == 'Acht')
caster = reset_case(sim, row)
caster.life = 900.
foes = [Unit(h, owner=1, x=90.) for h in range(1, 7)]
for foe in foes:
    foe.melee_attacker = True
sim.units += foes
howl = lambda: sim.call('TryHowl', caster, row['i'], sim.now)
for foe in foes[2:]: foe.buffs['BNht'] = 1
assert howl() == 0  # Two new threats among six already mostly covered.
sim.call('NoTarget', caster.handle, row['i'], sim.now)
assert load('units',caster.handle,3000 + row['i']) == sim.now + 1.5
sim.units = [caster, *foes[:2]]
caster.mana = 100.
assert howl() == 0
sim.units.append(foes[2]); foes[2].buffs.clear()
sim.accept = False
assert howl() == -1
sim.accept = True
assert howl() == 1 and howl() == 0
sim.units = [caster, *foes[3:]]
for foe in foes[3:]: foe.buffs.clear()
assert howl() == 1  # Different enemies in the same place still qualify.
sim.now += 4.
for foe in foes[3:]: foe.melee_attacker = False
assert howl() == 0  # Non-attackers cannot justify an attack-damage debuff.
print('PASS Howl cost, existing coverage, failed orders, early cleanse and fresh arrivals')

for row in (r for r in data if r['order'] == 'frostnova' or r['role'] == 5):
    for model in (old_sim, sim):
        caster = reset_case(model, row)
        nova = row['order'] == 'frostnova'
        foes = [Unit(h, owner=1, x=750. if nova else row['area'] + 50.) for h in (772, 774)]
        model.units.extend(foes)
        assert decide(model, caster) == (model is sim if nova else model is old_sim), row
        if nova:
            for foe in foes: foe.mechanical = True
            assert not decide(model, caster, 60.)

for row in (r for r in data if r['order'] == 'immolation'):
    caster = reset_case(sim, row)
    foe = Unit(772, owner=1, x=row['area'] - 1.)
    sim.units.append(foe)
    for attr in ('mechanical', 'magic_immune', 'flying', 'sleeping'):
        setattr(foe, attr, True)
        sim.call('ImmolationUpdate', caster, caster.handle)
        setattr(foe, attr, False)
    assert not sim.orders
    sim.accept = False
    sim.call('ImmolationUpdate', caster, caster.handle)
    assert load('units', caster.handle, 92) == 0
    sim.accept = True
    sim.call('ImmolationUpdate', caster, caster.handle)
    foe.x += 2.
    sim.call('ImmolationUpdate', caster, caster.handle)
    sim.call('ImmolationUpdate', caster, caster.handle)
    assert [o[1] for o in sim.orders] == ['immolation', 'immolation', 'unimmolation']

# Repeat the same reproducible 30-game-minute encounter before/after. Fixed
# processing cadence; engine effects and frame time are intentionally not modeled.
round3 = catalog_scenario(subprocess.check_output(['git','show','8cc8414:_aicast/zz_lib.j'],text=True,encoding='utf8'))
for label, model in [('old',old_sim), ('R3',round3), ('current',sim)]:
    rows = [next(r for r in data if r['order'] == order) for order in
            ('howlofterror', 'stomp', 'frostnova', 'shockwave', 'chainlightning', 'shadowstrike')]
    reset_case(model, rows[0])
    casters = [Unit(9000 + h, x=h % 8 * 2.) for h in range(48)]
    for h, caster in enumerate(casters):
        caster.type = 2000 + h % len(rows)
        caster.buffs[rows[h % len(rows)]['id']] = 1
    foes = [Unit(h + 1, owner=1) for h in range(96)]
    for foe in foes:
        foe.melee_attacker = True
    model.units = casters + foes
    model.counts.clear()
    for tick in range(1200):
        model.now = 100. + tick * 1.5
        phase = tick % 40 // 10
        for h, foe in enumerate(foes):
            foe.life = 0. if phase == 2 else 800.
            foe.x = (100., 310., 100., 750.)[phase] + h % 8
            foe.y = h % 12
        for caster in casters: decide(model, caster)
    print(f'DENSE {label}: 1800 simulated seconds, 48 casters/96 enemies, {len(model.orders)} orders, {dict(model.counts)}')

print('All offline checks passed. Native-call counts are workload measurements, not FPS results.')


# Real SPELL_FINISH is required before relaxing the inter-spell throttle.
finish_sim = catalog_scenario(source)
finish_sim.compile('OnSpellFinish', 'ProcessUnit', 'TryRestore', 'ReissueRecord')
finished_unit = reset_case(finish_sim, chain)
finish_sim.env.update(GetTriggerUnit=lambda: finished_unit, GetSpellAbilityId=lambda: chain['id'],
                      IsUnitIllusion=lambda u: False, IsUnitPaused=lambda u: False,
                      zzAIC_OID_ATTACK=851983)
for name in ('DoomBuff', 'DefendUpdate', 'EtherealUpdate', 'ImmolationUpdate', 'BerserkUpdate'):
    finish_sim.env['zzAIC_' + name] = lambda *args: None
attempts = []
finish_sim.env['zzAIC_TryCast'] = lambda *args: attempts.append(finish_sim.now)
for online, owner, version, ability, active, allowed in (
    (False, 0, 0, chain['id'], 1, True),
    (True, 0, 0, chain['id'], 1, False),
    (False, 1, 0, chain['id'], 1, False),
    (False, 0, 1, chain['id'], 1, False),
    (False, 0, 0, armor['id'], 1, False),
    (False, 0, 0, chain['id'], 0, False),
):
    state.clear()
    finish_sim.now = 100.
    finished_unit.owner = owner
    finish_sim.env['zzAIC_Online'] = online
    finish_sim.call('TrackState', finished_unit)
    finish_sim.call('CastSuccess', finished_unit, finished_unit.handle, chain['i'], 100.)
    save('units', finished_unit.handle, 0, version)
    save('units', finished_unit.handle, 10, active)
    finish_sim.env['GetSpellAbilityId'] = lambda: ability
    before = finish_sim.counts['range_scans']
    finish_sim.call('OnSpellFinish')
    assert has('units', finished_unit.handle, 89) == allowed
    assert finish_sim.counts['range_scans'] == before
finish_sim.env['zzAIC_Online'] = False
finished_unit.owner = 0
for completed, elapsed, quiet, hero, current, pending, expected in (
    (True, .599, False, False, 851983, False, False),
    (True, .601, False, False, 851983, False, True),
    (False, .601, False, False, 851983, False, False),
    (False, 3.01, False, False, 851983, False, True),
    (True, .601, True, False, 851983, False, False),
    (True, .601, False, True, 851983, False, False),
    (True, .601, False, False, 852089, False, False),
    (True, .601, False, False, 851983, True, False),
):
    state.clear()
    attempts.clear()
    finish_sim.now = 100.
    finished_unit.hero = hero
    finish_sim.env['GetUnitCurrentOrder'] = lambda u: current
    finish_sim.call('TrackState', finished_unit)
    finish_sim.call('CastSuccess', finished_unit, finished_unit.handle, chain['i'], 100.)
    if completed:
        save('units', finished_unit.handle, 89, 100.)
    save('units', finished_unit.handle, 10, int(pending))
    if quiet:
        save('units', finished_unit.handle, 40, 100.)
    finish_sim.now += elapsed
    finish_sim.call('ProcessUnit', finished_unit)
    assert bool(attempts) == expected, (completed, elapsed, quiet, hero, current, pending)
# A subsequent acceptance must discard completion from the previous spell.
save('units', finished_unit.handle, 89, 100.)
finish_sim.call('CastSuccess', finished_unit, finished_unit.handle, chain['i'], 101.)
assert not has('units', finished_unit.handle, 89)
print('PASS SPELL_FINISH ownership/online/command/ability gates, zero-query handler, completion throttle, interrupted/channel fallback and stale-event reset')


# Campaign Bloodfiend bonuses are player-only and cleave replacement is retry-safe.
armor_bonus_env = {
    'zzAIC_Online': False,
    'MAP_CONTROL_USER': 0,
    'GetUnitTypeId': lambda u: u.type,
    'GetOwningPlayer': lambda u: u.owner,
    'GetPlayerController': lambda p: p,
    'GetUnitAbilityLevel': lambda u, aid: u.buffs.get(aid, 0),
}
armor_additions = []
failed_bonus_abilities = set()
def add_armor_bonus(u, aid):
    armor_additions.append(aid)
    if aid in failed_bonus_abilities:
        return False
    u.buffs[aid] = 1
    return True
def remove_old_cleave(u, aid):
    return u.buffs.pop(aid, 0) > 0
def set_cleave_level(u, aid, level):
    u.buffs[aid] = level
    return level
armor_bonus_env['UnitAddAbility'] = add_armor_bonus
armor_bonus_env['UnitRemoveAbility'] = remove_old_cleave
armor_bonus_env['SetUnitAbilityLevel'] = set_cleave_level
compile_jass('zzAIC_DoomBuff', armor_bonus_env)
for unit_type, owner, online, existing, expected in (
    ('n603', 0, False, ('ACce',), ('AId1', 'AItg', 'ANca')),
    ('n603', 1, False, ('ACce',), ()),
    ('n603', 0, True, ('ACce',), ()),
    ('n603', 0, False, ('AId1', 'AItg', 'ANca'), ()),
    ('n606', 0, False, (), ('AItg',)),
    ('n606', 1, False, (), ()),
    ('n606', 0, True, (), ()),
    ('n606', 0, False, ('AItg',), ()),
    ('nfel', 0, False, (), ('AIth',)),
    ('nfel', 1, False, (), ()),
    ('nfel', 0, True, (), ()),
    ('nfel', 0, False, ('AIth',), ()),
    ('nfgb', 0, False, ('ACce',), ()),
    ('nbal', 0, False, (), ('AIt6', 'AId2', 'ACpv')),
    ('nba2', 0, False, (), ('AItf', 'AIat', 'AId4', 'AId2', 'ACpv', 'Afzy')),
):
    bonus_unit = Unit(22000, owner=owner)
    bonus_unit.type = unit_type
    bonus_unit.buffs = dict.fromkeys(existing, 1)
    armor_additions.clear()
    armor_bonus_env['zzAIC_Online'] = online
    armor_bonus_env['zzAIC_DoomBuff'](bonus_unit)
    armor_bonus_env['zzAIC_DoomBuff'](bonus_unit)
    assert tuple(armor_additions) == expected, (unit_type, owner, online, existing, armor_additions)
    if unit_type == 'n603' and owner == 0 and not online:
        assert bonus_unit.buffs.get('ANca') == 1 and 'ACce' not in bonus_unit.buffs
    elif 'ACce' in existing:
        assert bonus_unit.buffs['ACce'] == 1
# An unsuccessful replacement must retain the original passive until a retry succeeds.
bonus_unit = Unit(22001)
bonus_unit.type = 'n603'
bonus_unit.buffs = {'ACce': 1}
armor_bonus_env['zzAIC_Online'] = False
failed_bonus_abilities.add('ANca')
armor_bonus_env['zzAIC_DoomBuff'](bonus_unit)
assert bonus_unit.buffs == {'ACce': 1, 'AId1': 1, 'AItg': 1}
failed_bonus_abilities.clear()
armor_bonus_env['zzAIC_DoomBuff'](bonus_unit)
assert bonus_unit.buffs == {'AId1': 1, 'AItg': 1, 'ANca': 1}
bonus_unit.buffs.update({'ANca': 3, 'ACce': 1})
armor_bonus_env['zzAIC_DoomBuff'](bonus_unit)
assert bonus_unit.buffs == {'AId1': 1, 'AItg': 1, 'ANca': 1}
print('PASS campaign Bloodfiend/ Voidwalker/ Fel Stalker player-only bonuses, ownership/online/idempotence/retry and existing Doom Guard bonuses')
