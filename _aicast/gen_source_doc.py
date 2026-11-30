import io, re, datetime, os

BASE = r'D:\魔兽争霸3\_aicast'
OUT = r'D:\魔兽争霸3\自动放技能\自动放技能源码.txt'

globals_txt = io.open(os.path.join(BASE, 'zz_globals.j'), encoding='utf-8').read().rstrip() + '\n'
lib_txt = io.open(os.path.join(BASE, 'zz_lib.j'), encoding='utf-8').read().rstrip() + '\n'

patched = io.open(os.path.join(BASE, 'Blizzard_patched.j'), encoding='latin-1').read()
m = re.search(r"set zzAIC_AbilId\[0\].*?(?=\n    set zzAIC_AbilCount = \d+\n)", patched, re.S)
assert m, 'table block not found'
table = m.group(0)
count = len(re.findall(r"set zzAIC_AbilId\[", table))

today = datetime.date.today().strftime('%Y-%m-%d')
line = '=' * 78

doc = []
doc.append('\ufeff' + line)
doc.append('魔兽争霸3 1.27b 自动施法 Mod —— 源码（JASS 文本）')
doc.append('版本：%d 条技能表　生成日期：%s' % (count, today))
doc.append(line)
doc.append('')
doc.append('【一、注入位置说明】')
doc.append('')
doc.append('整个功能由三段代码组成，全部写进 Scripts\\Blizzard.j：')
doc.append('')
doc.append('  1. 全局声明  -> 放进 Blizzard.j 开头的 globals ... endglobals 块内')
doc.append('  2. 函数库    -> 放在 InitBlizzard() 函数定义之前')
doc.append('  3. 一行调用  -> 放在 InitBlizzard() 函数体末尾：call zzAIC_Init()')
doc.append('')
doc.append('改完后把 Blizzard.j 写回 War3Patch.mpq 与 patch.mpq 的 Scripts\\Blizzard.j')
doc.append('（游戏必须完全退出）。')
doc.append('')
doc.append(line)
doc.append('【二、全局声明】')
doc.append(line)
doc.append('')
doc.append(globals_txt)
doc.append(line)
doc.append('【三、函数库】')
doc.append(line)
doc.append('')
doc.append(lib_txt.replace('//__TABLE__','// （此处由生成器插入 %d 条技能表赋值，完整内容见第五部分）' % count))
doc.append(line)
doc.append('【四、初始化调用】')
doc.append(line)
doc.append('')
doc.append('// 放在 InitBlizzard() 的最后一行之前：')
doc.append('    call zzAIC_Init()')
doc.append('')
doc.append(line)
doc.append('【五、技能表（%d 条）】' % count)
doc.append(line)
doc.append('')
doc.append('// 这些赋值语句由生成器写入 zzAIC_BuildTable() 函数内，')
doc.append('// 技能按优先级从高到低排列，数组下标即尝试顺序。')
doc.append('')
doc.append('    set zzAIC_AbilCount = 0')
doc.append(table)
doc.append('')
doc.append('    set zzAIC_AbilCount = %d' % count)

io.open(OUT, 'w', encoding='utf-8', newline='\r\n').write('\n'.join(doc))
print('wrote', OUT, 'entries', count, 'bytes', os.path.getsize(OUT))
