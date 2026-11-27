# -*- coding: utf-8 -*-
# 校验 index.html 更新结果
P = 'D:/gitee/ai-spaceKeeper/design/index.html'
s = open(P, encoding='utf-8').read()

print('文件大小:', len(s), '字符')
print('旧图形 M23.13 残留:', s.count('M23.13'))
print('AI 芯片 sparkle 出现:', s.count('points="75,17.5'))
print('data-theme 块(含html属性):', s.count('[data-theme='), '+1(html)')
print('THEMES 条目:', s.count("id:'"))
print('说明含“AI 芯片”:', 'AI 芯片' in s)
print('标题含“八款皮肤主题”:', '八款皮肤主题' in s)
print('tags 含“8 款皮肤”:', '8 款皮肤' in s)

# 主题 id 清单
import re
ids = re.findall(r"id:'([a-z\-]+)'", s)
print('主题ID:', ids)

# 基本标签配对检查（忽略自闭合 / void 元素）
VOID = {'br','img','meta','link','input','hr','area','base','col','embed','source','track','wbr'}
SVG = {'rect','circle','line','polygon','path','stop','use','g','defs','linearGradient','radialGradient','svg','polyline'}
class Chk:
    def __init__(self):
        self.stack=[]; self.err=[]
    def feed(self, html):
        # 极简：仅检查 <div>/<section>/<script> 等主结构配对
        for m in re.finditer(r'<(/?)(div|section|script|style|body|html|head)(\b[^>]*)>', html):
            close, tag, attrs = m.group(1), m.group(2).lower(), m.group(3)
            if attrs.strip().endswith('/'):
                continue
            if not close:
                self.stack.append(tag)
            else:
                if self.stack and self.stack[-1]==tag:
                    self.stack.pop()
                else:
                    self.err.append(f'闭合不匹配 {tag}, 栈顶 {self.stack[-1] if self.stack else None}')
c=Chk(); c.feed(s)
print('主结构未闭合栈:', c.stack)
print('配对错误:', c.err if c.err else '无')
print('RESULT:', 'OK' if not c.stack and not c.err else 'FAIL')