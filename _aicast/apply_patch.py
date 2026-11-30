import os
import sys
import hashlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from mpq_patch import Archive, cmd_replace  # noqa: E402

WAR3 = r'D:\魔兽争霸3\Warcraft III'
SRC = os.path.join(HERE, 'Blizzard_patched.j')
NAME = r'Scripts\Blizzard.j'
TARGETS = ['War3Patch.mpq', 'patch.mpq']


def md5(data):
    return hashlib.md5(data).hexdigest()


def main():
    if not os.path.isfile(SRC):
        print('找不到 Blizzard_patched.j')
        return 1
    payload = open(SRC, 'rb').read()
    print('补丁文件: %d 字节  md5=%s' % (len(payload), md5(payload)))
    failed = []
    for t in TARGETS:
        path = os.path.join(WAR3, t)
        print('--- %s ---' % t)
        if not os.path.isfile(path):
            print('  找不到这个 MPQ')
            failed.append(t)
            continue
        try:
            a = Archive(path)
        except Exception as e:
            print('  读取失败: %s' % e)
            failed.append(t)
            continue
        hits = a.find(NAME)
        if not hits:
            print('  包里没有 Scripts\\Blizzard.j')
            failed.append(t)
            continue
        fpos, csize, size, flags = a.block(hits[0][3])
        if size == len(payload):
            try:
                data, _ = a.read(NAME)
            except Exception:
                data = b''
            if data == payload:
                print('  已经是补丁版，跳过')
                continue
        try:
            cmd_replace(path, NAME, SRC)
        except PermissionError:
            print('  文件被占用：请先完全退出游戏（War3.exe）再运行')
            failed.append(t)
            continue
        try:
            a2 = Archive(path)
            data, _ = a2.read(NAME)
            if data == payload:
                print('  写入成功，校验通过 (%d 字节)' % len(data))
            else:
                print('  写入后校验不一致！请用 还原.bat 恢复')
                failed.append(t)
        except Exception as e:
            print('  写入后校验失败: %s' % e)
            failed.append(t)
    if failed:
        print('\n未完成: %s' % ', '.join(failed))
        return 1
    print('\n全部完成。直接启动游戏即可，补丁对所有战役和自定义地图生效。')
    return 0


if __name__ == '__main__':
    sys.exit(main())
