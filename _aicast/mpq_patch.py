"""Minimal MPQ v1 file replacer (handles encrypted hash/block tables).

Usage:
  python mpq_patch.py inspect <archive>
  python mpq_patch.py read <archive> <name> [outfile]
  python mpq_patch.py replace <archive> <name> <sourcefile> [--dry]
"""
import struct
import sys
import os

CRYPT = [0] * 0x500


def _build_crypt():
    seed = 0x00100001
    for i in range(0x100):
        index = i
        for _ in range(5):
            seed = (seed * 125 + 3) % 0x2AAAAB
            temp1 = (seed & 0xFFFF) << 0x10
            seed = (seed * 125 + 3) % 0x2AAAAB
            temp2 = seed & 0xFFFF
            CRYPT[index] = (temp1 | temp2) & 0xFFFFFFFF
            index += 0x100


_build_crypt()


def mpq_hash(name, htype):
    seed1 = 0x7FED7FED
    seed2 = 0xEEEEEEEE
    for ch in name.upper():
        c = ord(ch)
        seed1 = (CRYPT[(htype << 8) + c] ^ ((seed1 + seed2) & 0xFFFFFFFF)) & 0xFFFFFFFF
        seed2 = (c + seed1 + seed2 + (seed2 << 5) + 3) & 0xFFFFFFFF
    return seed1


def find_header(data):
    idx = data.find(b'MPQ\x1a', 0, 0x1000)
    if idx < 0:
        raise SystemExit('MPQ header not found')
    return idx


def align(v, a):
    return (v + a - 1) // a * a


def crypt_block(data, key, decrypt=True):
    """MPQ table crypt. Seed state always advances from the plaintext value."""
    n = len(data) // 4
    vals = list(struct.unpack('<%dI' % n, data[:n * 4]))
    seed1 = key & 0xFFFFFFFF
    seed2 = 0xEEEEEEEE
    out = []
    for v in vals:
        seed2 = (seed2 + CRYPT[(seed1 & 0xFF) + 0x400]) & 0xFFFFFFFF
        w = (v ^ ((seed1 + seed2) & 0xFFFFFFFF)) & 0xFFFFFFFF
        plain = w if decrypt else v
        seed1 = (((((~seed1) & 0xFFFFFFFF) << 0x15) + 0x11111111) & 0xFFFFFFFF) | (seed1 >> 0x0B)
        seed1 &= 0xFFFFFFFF
        seed2 = (plain + seed2 + (seed2 << 5) + 3) & 0xFFFFFFFF
        out.append(w)
    return struct.pack('<%dI' % n, *out)


class Archive:
    def __init__(self, path):
        self.path = path
        with open(path, 'rb') as f:
            self.data = f.read()
        self.base = find_header(self.data)
        (magic, hsize, asize, ver, shift, hpos, bpos, hcount, bcount) = struct.unpack_from(
            '<4sIIHHIIII', self.data, self.base)
        self.hsize, self.asize, self.ver, self.shift = hsize, asize, ver, shift
        self.hpos, self.bpos, self.hcount, self.bcount = hpos, bpos, hcount, bcount
        self.sector = 512 << shift
        self.hash_table = self._read_table(hpos, hcount * 16, '(hash table)')
        self.block_table = self._read_table(bpos, bcount * 16, '(block table)')

    def _read_table(self, pos, size, name):
        raw = self.data[self.base + pos: self.base + pos + size]
        key = mpq_hash(name, 3)
        dec = crypt_block(raw, key)
        if name == '(hash table)':
            n1, n2, loc, plat, blk = struct.unpack_from('<IIHHI', dec, 0)
            if not (blk < self.bcount or blk == 0xFFFFFFFF):
                print('WARN: hash table does not look decrypted')
        return dec

    def find(self, name):
        h1 = mpq_hash(name, 1)
        h2 = mpq_hash(name, 2)
        hits = []
        for i in range(self.hcount):
            n1, n2, loc, plat, blk = struct.unpack_from('<IIHHI', self.hash_table, i * 16)
            if n1 == h1 and n2 == h2:
                hits.append((i, loc, plat, blk))
        return hits

    def block(self, idx):
        return struct.unpack_from('<IIII', self.block_table, idx * 16)

    def read(self, name):
        hits = self.find(name)
        if not hits:
            raise SystemExit('not found: %s' % name)
        idx, loc, plat, blk = hits[0]
        fpos, csize, size, flags = self.block(blk)
        raw = self.data[self.base + fpos: self.base + fpos + csize]
        if flags & 0x00000100 or flags & 0x00000200:
            raise SystemExit('compressed file, not supported for reading here')
        return raw[:size], flags


def cmd_inspect(path):
    a = Archive(path)
    print('archive=%s base=%d version=%d sector=%d' % (path, a.base, a.ver, a.sector))
    print('hash table %d entries @%d, block table %d entries @%d, size=%d' % (
        a.hcount, a.hpos, a.bcount, a.bpos, a.asize))
    hits = a.find('Scripts\\Blizzard.j')
    print('Scripts\\Blizzard.j ->', hits)
    for i, loc, plat, blk in hits[:1]:
        print('   block:', a.block(blk))


def cmd_read(path, name, out=None):
    a = Archive(path)
    payload, flags = a.read(name)
    print('read %d bytes flags=0x%08X' % (len(payload), flags))
    if out:
        open(out, 'wb').write(payload)
        print('written', out)


def cmd_replace(path, name, source, dry=False):
    a = Archive(path)
    hits = a.find(name)
    if not hits:
        raise SystemExit('file not found: %s' % name)
    idx, loc, plat, blk = hits[0]
    fpos, csize, size, flags = a.block(blk)
    print('found entry=%d locale=0x%X block=%d pos=%d csize=%d size=%d flags=0x%08X' % (
        idx, loc, blk, fpos, csize, size, flags))
    payload = open(source, 'rb').read()
    end = align(a.base + a.asize, a.sector)
    new_entry = struct.pack('<IIII', end - a.base, len(payload), len(payload), 0x80000000)
    print('append %d bytes at %d, new flags 0x80000000' % (len(payload), end))
    if dry:
        print('dry run')
        return
    # rewrite block table entry (encrypted in place)
    bt = bytearray(a.block_table)
    bt[blk * 16: blk * 16 + 16] = new_entry
    enc_bt = crypt_block(bytes(bt), mpq_hash('(block table)', 3), decrypt=False)
    new_end = end + len(payload)
    arch_end = align(new_end, a.sector)
    with open(path, 'r+b') as f:
        f.seek(0, os.SEEK_END)
        cur = f.tell()
        if cur < end:
            f.write(b'\0' * (end - cur))
        f.seek(end)
        f.write(payload)
        if arch_end > new_end:
            f.write(b'\0' * (arch_end - new_end))
        f.seek(a.base + a.bpos)
        f.write(enc_bt)
        f.seek(a.base + 8)
        f.write(struct.pack('<I', arch_end - a.base))
    print('done, archive size -> %d' % (arch_end - a.base))


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'inspect':
        cmd_inspect(sys.argv[2])
    elif cmd == 'read':
        cmd_read(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else None)
    elif cmd == 'replace':
        cmd_replace(sys.argv[2], sys.argv[3], sys.argv[4], '--dry' in sys.argv)
    else:
        raise SystemExit('unknown command')
