# -*- coding: utf-8 -*-
r"""camp5_extract.py - 从一个 .w3n 战役里取出对象数据（支持扇区压缩）。

用法：python camp5_extract.py "<w3n路径>" [输出目录]
"""
import bz2
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from mpq_patch import Archive, mpq_hash, crypt_block  # noqa: E402

WANT = ['war3campaign.w3a', 'war3campaign.w3u', 'war3campaign.w3t',
        'war3campaign.w3b', 'war3campaign.w3h', 'war3campaign.w3q',
        'war3campaign.w3d', 'war3campaign.w3f']


def decompress_stream(buf, mask):
    if mask & 0x02:
        try:
            return zlib.decompress(buf)
        except zlib.error:
            return zlib.decompress(buf, -15)
    if mask & 0x10:
        return bz2.decompress(buf)
    raise SystemExit('unsupported mask 0x%02x' % mask)


def read_entry(a, name):
    hits = a.find(name)
    if not hits:
        return None, 0
    idx, loc, plat, blk = hits[0]
    fpos, csize, size, flags = a.block(blk)
    raw = a.data[a.base + fpos: a.base + fpos + csize]
    if flags & 0x00010000:
        key = mpq_hash(name.replace('/', '\\').split('\\')[-1], 3)
        raw = crypt_block(raw, key)
    if not (flags & 0x00000200) or csize >= size:
        return raw[:size], flags

    sector = 512 << a.shift
    if size <= sector:
        return decompress_stream(raw[1:], raw[0])[:size], flags

    n = (size + sector - 1) // sector
    offs = list(struct.unpack_from('<%dI' % (n + 1), raw, 0))
    out = bytearray()
    for i in range(n):
        chunk = raw[offs[i]:offs[i + 1]]
        out += decompress_stream(chunk[1:], chunk[0])
    return bytes(out[:size]), flags


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    path = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, 'camp5')
    os.makedirs(out, exist_ok=True)
    print('archive: %.0f MB' % (os.path.getsize(path) / 1048576.0))
    a = Archive(path)
    for name in WANT:
        try:
            data, flags = read_entry(a, name)
        except SystemExit as e:
            print('  %-24s SKIP (%s)' % (name, e))
            continue
        if data is None:
            print('  %-24s not found' % name)
            continue
        with open(os.path.join(out, name), 'wb') as f:
            f.write(data)
        print('  %-24s %8d bytes flags=0x%08x' % (name, len(data), flags))
    print('out ->', out)
    return 0


if __name__ == '__main__':
    sys.exit(main())
