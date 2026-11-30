# -*- coding: utf-8 -*-
r"""compact_mpq.py - 把两个 MPQ 压回接近原始体积。

apply_patch 是"追加式"写入：每次改版都往 MPQ 尾部追加一整块约 700KB，
旧块留在文件里但不再被索引。迭代多次后体积会肉眼可见地变大
（实测 War3Patch.mpq 从 54MB 涨到 100MB，patch.mpq 从 24MB 涨到 74MB）。

这个脚本干两件事：
  1. 用 自动放技能\backup\*.bak（原始官方文件）覆盖回游戏目录
  2. 重新跑 apply_patch.py，写入当前构建
结果：体积回到"原始 + 1 块"（约 +700KB），游戏行为完全一样。

要求：游戏完全关闭。
用法：cd _aicast && python compact_mpq.py
"""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
WAR3 = r'D:\魔兽争霸3\Warcraft III'
BACKUP = os.path.join(os.path.dirname(HERE), '自动放技能', 'backup')
TARGETS = ['War3Patch.mpq', 'patch.mpq']


def game_running():
    try:
        out = subprocess.run(['tasklist'], capture_output=True, text=True, timeout=20).stdout.lower()
    except Exception:
        return False
    return 'war3.exe' in out


def size_mb(path):
    return os.path.getsize(path) / 1048576.0 if os.path.isfile(path) else 0.0


def main():
    if game_running():
        print('[x] 游戏正在运行，请先完全退出（任务管理器里不能有 War3.exe）')
        return 1
    for t in TARGETS:
        bak = os.path.join(BACKUP, t + '.bak')
        dst = os.path.join(WAR3, t)
        if not os.path.isfile(bak):
            print('[x] 缺少备份：%s' % bak)
            return 1
        before = size_mb(dst)
        shutil.copy2(bak, dst)
        print('[ok] %-16s %.1f MB -> %.1f MB（已还原官方原件）' % (t, before, size_mb(dst)))
    print('--- 重新写入当前构建 ---')
    r = subprocess.run([sys.executable, os.path.join(HERE, 'apply_patch.py')], cwd=HERE)
    if r.returncode != 0:
        print('[x] apply_patch.py 失败')
        return 1
    print('--- 结果 ---')
    total = 0.0
    for t in TARGETS:
        dst = os.path.join(WAR3, t)
        total += size_mb(dst)
        print('%-16s %.1f MB' % (t, size_mb(dst)))
    print('合计 %.1f MB' % total)
    return 0


if __name__ == '__main__':
    sys.exit(main())
