"""Build the Round 12 map using the extracted campaign objects and classic game SLKs."""
import argparse
import json
from pathlib import Path
import re
import struct
from mpq_patch import Archive, mpq_hash, crypt_block

HERE = Path(__file__).resolve().parent
ROSTERS = ((('nbal', 4), ('n60J', 4), ('ninf', 2), ('u603', 2)),
           (('n603', 6), ('nfel', 3), ('n606', 3)))
NAME = '恶魔镜像 第12轮'


def pack(fmt, *args):
    return struct.pack('<' + fmt, *args)


def text(value):
    return value.encode('utf8') + b'\0'


def object_subset(data, selected, levels=False):
    """Copy complete records byte-for-byte, retaining original/custom sections."""
    result = bytearray(data[:4])
    offset = 4
    fields = {}
    for custom in (False, True):
        records = []
        count, = struct.unpack_from('<I', data, offset)
        offset += 4
        for _ in range(count):
            start = offset
            base, new, changes = struct.unpack_from('<4s4sI', data, offset)
            uid = (new if custom else base).decode('ascii')
            offset += 12
            values = {}
            for _ in range(changes):
                field, kind = struct.unpack_from('<4sI', data, offset)
                offset += 8 + 8 * levels
                if kind == 3:
                    end = data.index(b'\0', offset)
                    values[field.decode()] = data[offset:end].decode('utf8')
                    offset = end + 1
                elif kind in (0, 1, 2):
                    offset += 4
                else:
                    raise ValueError((uid, field, kind))
                assert data[offset:offset+4] in (base, new, bytes(4))
                offset += 4
            if uid in selected:
                fields[uid] = (base.decode(), values)
                records.append(data[start:offset])
        result += pack('I', len(records)) + b''.join(records)
    assert offset == len(data)
    return bytes(result), fields


def terrain_files():
    size = 64
    cells = size * 4
    terrain = b'W3E!' + pack('i',11) + b'L' + pack('ii',0,1) + b'Lgrs' + pack('i',1) + b'CLdi'
    terrain += pack('iiff',size+1,size+1,-4096.,-4096.) + pack('HHBBB',8192,8192,0,0,2) * (size+1)**2
    # Middle 2048 world units block walking, flying and building across the entire width.
    pathing = b''.join(bytes([0x0e if 96 <= y < 160 else 0]) * cells for y in range(cells))
    return {'war3map.w3e': terrain, 'war3map.wpm': b'MP3W' + pack('iii',0,cells,cells) + pathing,
            'war3map.shd': bytes(cells**2), 'war3map.doo': b'W3do' + pack('iiiii',8,11,0,0,0),
            'war3mapUnits.doo': b'W3do' + pack('iii',8,11,0)}


def map_info():
    data = pack('iii',25,1,6061) + text(NAME) + text('Codex') + text('玩家2选择电脑（疯狂）；上 A 下 B，各 12 对 12。') + text('单人')
    data += pack('8f',-3584.,-3584.,3584.,3584.,-3584.,3584.,3584.,-3584.) + pack('4i',4,4,4,4)
    data += pack('iiI',56,56,0x140) + b'L' + pack('i',-1) + text('')*4 + pack('i',1) + text('')*4
    data += pack('ifff4B',0,3000.,5000.,0.5,0,0,0,255) + bytes(4) + text('Default') + b'L' + bytes([255]*4)
    data += pack('i',2)
    for pid, x, label in ((0,-1400.,'我方'),(1,1400.,'电脑')):
        data += pack('iiii',pid,1,1,1) + text(label) + pack('ffII',x,2048.,0,0)
    return data + pack('iII',2,0,1) + text('我方') + pack('II',0,2) + text('电脑') + pack('4i',0,0,0,0)


def archive(members):
    capacity = 32
    hashes = [(0xffffffff,0xffffffff,0xffff,0xffff,0xffffffff)] * capacity
    blocks = []
    data = bytearray(32)
    for idx,(name,body) in enumerate(members.items()):
        slot = mpq_hash(name,0) % capacity
        while hashes[slot][-1] != 0xffffffff:
            slot = (slot+1) % capacity
        hashes[slot] = (mpq_hash(name,1),mpq_hash(name,2),0,0,idx)
        blocks.append((len(data),len(body),len(body),0x80000000))
        data += body
    hpos = len(data)
    data += crypt_block(b''.join(pack('IIHHI',*h) for h in hashes),mpq_hash('(hash table)',3),False)
    bpos = len(data)
    data += crypt_block(b''.join(pack('4I',*b) for b in blocks),mpq_hash('(block table)',3),False)
    data[:32] = pack('4sIIHHIIII',b'MPQ\x1a',32,len(data),0,3,hpos,bpos,capacity,len(blocks))
    header = b'HM3W' + pack('i',0) + text(NAME) + pack('II',0x140,2)
    return header.ljust(512,b'\0') + data


def build(directory, output):
    members = terrain_files()
    selected = {uid for roster in ROSTERS for uid,_ in roster}
    units, fields = object_subset((directory/'war3campaign.w3u').read_bytes(), selected)
    members['war3map.w3u'] = units
    unit_slk = {row['unitAbilID']:row for row in json.loads((HERE/'UnitAbilities.slk.json').read_text(encoding='utf8'))}
    code = []
    skills = set()
    for lane, roster in enumerate(ROSTERS,1):
        slot = 0
        lane_skills = set()
        for uid,count in roster:
            base, values = fields.get(uid,(uid,{}))
            lane_skills.update(values.get('uabi',unit_slk[base]['abilList']).split(','))
            for _ in range(count):
                code.append(f"call MirrorSpawn({lane},{slot},'{uid}')")
                slot += 1
        assert slot == 12
        for aid in sorted(lane_skills):
            assert len(aid) == 4
            code.append(f"call MirrorSpell({lane},'{aid}')")
        skills.update(lane_skills)
    members['war3map.w3a'], _ = object_subset((directory/'war3campaign.w3a').read_bytes(),skills,True)
    references = set(re.findall(rb'TRIGSTR_(\d+)',units + members['war3map.w3a']))
    wts = (directory/'war3campaign.wts').read_text(encoding='utf-8-sig')
    strings = {int(idx):value for idx,value in re.findall(r'STRING\s+(\d+)\s*\{(.*?)\}',wts,re.S)}
    for uid in sorted(selected):
        token = fields.get(uid, (uid, {}))[1].get('unam', '')
        match = re.fullmatch(r'TRIGSTR_(\d+)', token)
        label = strings[int(match[1])].strip() if match else token or uid
        code.append(f"call SaveStr(book,4,'{uid}',{json.dumps(label, ensure_ascii=False)})")
    members['war3map.wts'] = ''.join(f'STRING {idx}\n{{{strings[idx]}}}\n' for idx in sorted({int(v) for v in references})).encode('utf8')
    members['war3map.w3i'] = map_info()
    script = (HERE/'mirror_round.j').read_text(encoding='utf8').replace('//__MIRROR_ROSTER__','\n    '.join(code))
    members['war3map.j'] = script.encode('utf8')
    members['(listfile)'] = ('\r\n'.join([*members,'(listfile)'])+'\r\n').encode()
    output.parent.mkdir(parents=True,exist_ok=True)
    temp = output.with_suffix('.w3x.tmp')
    temp.write_bytes(archive(members))
    check = Archive(temp)
    for name, expected in members.items():
        assert check.read(name)[0] == expected, name
    temp.replace(output)
    print(output, output.stat().st_size, 'bytes, all members verified')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('extracted_campaign',type=Path)
    parser.add_argument('output',type=Path)
    args = parser.parse_args()
    build(args.extracted_campaign,args.output)
