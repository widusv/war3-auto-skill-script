# -*- coding: utf-8 -*-
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
P = os.path.join(HERE, 'camp_custom.json')

ADD = {
    # 一档：基础已在表里
    'A6A8': 'ACfl', 'A6D3': 'ACfl', 'A6DB': 'ACfl',
    'A60Y': 'AChv', 'A68X': 'Acmg', 'A6CZ': 'Ahwd',
    'A67J': 'Amls', 'A67W': 'Arej', 'A66S': 'Aroa', 'A67Y': 'Aroa',
    # 二档：新增 EXTRA 基础
    'A63T': 'ACfn', 'A64V': 'ACpa', 'A66M': 'ACsl',
    'A688': 'Acht', 'A68B': 'Acht',
    'A61J': 'Aphx',
    'A62N': 'Absk', 'A63N': 'Absk', 'A650': 'Absk', 'A65D': 'Absk', 'A65P': 'Absk',
    'A67V': 'Absk', 'A69Z': 'Absk', 'A6A4': 'Absk', 'A6AH': 'Absk', 'A6AU': 'Absk',
    'A6C4': 'Absk', 'A6DF': 'Absk', 'A6DQ': 'Absk', 'A6DV': 'Absk', 'A6EG': 'Absk',
    'A696': 'Afzy', 'A6CQ': 'Afzy', 'A6D5': 'Afzy',
    'A67L': 'ANss', 'A62Z': 'ACmf', 'A639': 'Alsh',
    'A689': 'Atau', 'A69L': 'Atau',
    'A65R': 'AUds',
}

cur = json.load(open(P, encoding='utf-8'))
before = len(cur)
new = {k: v for k, v in ADD.items() if k not in cur}
skipped = len(ADD) - len(new)
cur.update(new)
with open(P, 'w', encoding='utf-8', newline='\r\n') as f:
    json.dump(cur, f, ensure_ascii=False, indent=0)
print('camp_custom: %d -> %d（新增 %d，已存在跳过 %d）' % (before, len(cur), len(new), skipped))
