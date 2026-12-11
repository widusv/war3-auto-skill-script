# -*- coding: utf-8 -*-
r"""sync_share.py - 每次改完构建必须跑这一个命令。

做完的事：
  1. 把 Blizzard_patched.j 复制到 自动放技能\files\Blizzard.j
  2. 重新生成 自动放技能\自动放技能源码.txt（253 条）
  3. 同步文档/用户手册.md 到分享包 README.txt，再核对脚本 MD5 一致
  4. 打印"还得人工确认"的清单

用法：  python sync_share.py
"""
import hashlib
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.path.join(HERE, 'Blizzard_patched.j')
SHARE = os.path.join(os.path.dirname(HERE), '自动放技能')
DST = os.path.join(SHARE, 'files', 'Blizzard.j')
README_SOURCE = os.path.join(os.path.dirname(HERE), '文档', '用户手册.md')
README_DEST = os.path.join(SHARE, 'README.txt')


def md5(path):
    with open(path, 'rb') as f:
        return hashlib.md5(f.read()).hexdigest()


def main():
    if not os.path.isfile(BUILD):
        print('[x] 没有 Blizzard_patched.j，先跑 build_patch.py')
        return 1

    os.makedirs(os.path.dirname(DST), exist_ok=True)
    with open(README_SOURCE, 'rb') as source, open(README_DEST, 'wb') as destination:
        destination.write(source.read())
    with open(BUILD, 'rb') as s:
        payload = s.read()
    with open(DST, 'wb') as d:
        d.write(payload)

    r = subprocess.run([sys.executable, os.path.join(HERE, 'gen_source_doc.py')],
                       cwd=HERE, capture_output=True, text=True)
    if r.returncode != 0:
        print('[x] gen_source_doc.py 失败：')
        print(r.stdout[-2000:])
        print(r.stderr[-2000:])
        return 1
    print('[ok] 源码文档：', r.stdout.strip())

    hb, hd = md5(BUILD), md5(DST)
    print('[ok] 产物 %d 字节  md5=%s' % (len(payload), hb))
    if hb != hd:
        print('[x] 分享包 MD5 不一致：%s' % hd)
        return 1
    print('[ok] 分享包已同步，MD5 一致')

    print('''
------------------------------------------------------------
还得人工确认这三件事（脚本替代不了）：
  1. MPQ 是否已写入       -> python apply_patch.py（游戏必须全关）
  2. 文档/用户手册.md 是否要改 -> 命令 / 参数 / 行为有变动就必须改
  3. 交接说明.md 是否要改  -> 文件清单 / 流程 / 命令表有变动就必须改
------------------------------------------------------------''')
    return 0


if __name__ == '__main__':
    sys.exit(main())
