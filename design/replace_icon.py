# -*- coding: utf-8 -*-
# 一次性更新 design/index.html：图标全部换 AI 芯片 + 主题升级为 8 款
import re

P = 'D:/gitee/ai-spaceKeeper/design/index.html'
s = open(P, encoding='utf-8').read()

PINS = '''<line x1="31" y1="42" x2="25" y2="42"/><line x1="31" y1="50" x2="25" y2="50"/><line x1="31" y1="58" x2="25" y2="58"/>
    <line x1="69" y1="42" x2="75" y2="42"/><line x1="69" y1="50" x2="75" y2="50"/><line x1="69" y1="58" x2="75" y2="58"/>
    <line x1="42" y1="31" x2="42" y2="25"/><line x1="50" y1="31" x2="50" y2="25"/><line x1="58" y1="31" x2="58" y2="25"/>
    <line x1="42" y1="69" x2="42" y2="75"/><line x1="50" y1="69" x2="50" y2="75"/><line x1="58" y1="69" x2="58" y2="75"/>'''

LINKS = '''<line x1="50" y1="50" x2="50" y2="42"/><line x1="50" y1="50" x2="50" y2="58"/>
    <line x1="50" y1="50" x2="42" y2="50"/><line x1="50" y1="50" x2="58" y2="50"/>'''

NODES = '''<circle cx="50" cy="42" r="2.4" fill="#7DD3FC"/>
  <circle cx="50" cy="58" r="2.4" fill="#7DD3FC"/>
  <circle cx="42" cy="50" r="2.4" fill="#7DD3FC"/>
  <circle cx="58" cy="50" r="2.4" fill="#7DD3FC"/>
  <circle cx="50" cy="50" r="4.4" fill="#00D4FF"/>
  <polygon points="75,17.5 76.7,21.3 80.5,23 76.7,24.7 75,28.5 73.3,24.7 69.5,23 73.3,21.3" fill="#B4F0FF"/>'''

AI_TOP = '''<defs>
    <linearGradient id="bgG" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#1B2A4A"/><stop offset="1" stop-color="#0A1228"/>
    </linearGradient>
    <linearGradient id="chipG" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#2D5FC8"/><stop offset="1" stop-color="#172D6E"/>
    </linearGradient>
  </defs>
  <rect x="0" y="0" width="100" height="100" rx="22" fill="url(#bgG)"/>
  <g stroke="#00D4FF" stroke-width="1.6" stroke-linecap="round">'''

AI_MID = '''</g>
  <rect x="31" y="31" width="38" height="38" rx="8" fill="url(#chipG)" stroke="#60A5FA" stroke-width="1.6"/>
  <g stroke="#7DD3FC" stroke-width="1.3">'''

AI_END = '''</g>
  '''

AI_BODY = AI_TOP + PINS + AI_MID + LINKS + AI_END + NODES

count_before = s.count('M23.13')

# 1) HTML 静态 svg -> AI 芯片
head, sep, tail = s.partition('<script>')

def repl_fixed(m):
    b = m.group(0)
    if 'M23.13' not in b:
        return b
    op = re.match(r'<svg[^>]*>', b).group(0)
    return op + '\n' + AI_BODY + '\n      </svg>'

head = re.sub(r'(?s)<svg\b[^>]*>.*?</svg>', repl_fixed, head)

# 2) ICON_BODY 常量
s2 = head + sep + tail
s2 = re.sub(r'(?s)const ICON_BODY = `.*?`;',
            lambda m: 'const ICON_BODY = `\n' + AI_BODY + '\n`;', s2)

# 3) bgRow 动态芯片模板
BG_TOP = '''c.innerHTML=`<svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
    <defs><linearGradient id="b${b.name}" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="${b.c1}"/><stop offset="1" stop-color="${b.c2}"/>
    </linearGradient></defs>
    <rect x="0" y="0" width="100" height="100" rx="22" fill="url(#b${b.name})"/>
    <g stroke="#00D4FF" stroke-width="1.6" stroke-linecap="round">'''
BG_MID = '''</g>
    <rect x="31" y="31" width="38" height="38" rx="8" fill="#2D5FC8" stroke="#60A5FA" stroke-width="1.6"/>
    <g stroke="#7DD3FC" stroke-width="1.3">'''
BG_END = '''</g>
    '''
BG_TAIL = '''
  </svg>`;'''
BGROW = BG_TOP + PINS + BG_MID + LINKS + BG_END + NODES + BG_TAIL
s2 = re.sub(r'(?s)c\.innerHTML=`<svg viewBox="0 0 100 100".*?</svg>`;', lambda m: BGROW, s2)

# 4) THEMES 数组 -> 8 款
THEMES_NEW = '''const THEMES=[
  {id:'deep-classic',name:'墨夜',tag:'护眼',en:'Ink Night · 护眼',bg:'#18181E',bg2:'#2B2B34',accent:'#5CA6FF',accent2:'#8AC0FF',text:'#E8E8EE',
    swatches:['#18181E','#202027','#2B2B34','#5CA6FF','#8AC0FF','#E8E8EE']},
  {id:'obsidian-classic',name:'暖檀',tag:'护眼',en:'Warm Sandalwood · 护眼',bg:'#121213',bg2:'#252527',accent:'#ECA858',accent2:'#F5C77E',text:'#ECE9E2',
    swatches:['#121213','#1A1A1B','#252527','#ECA858','#F5C77E','#ECE9E2']},
  {id:'aurora-classic',name:'苔青',tag:'护眼',en:'Moss Green · 护眼',bg:'#0F181B',bg2:'#213034',accent:'#52D2C4',accent2:'#7FE8DC',text:'#E0F0F0',
    swatches:['#0F181B','#172326','#213034','#52D2C4','#7FE8DC','#E0F0F0']},
  {id:'daylight-classic',name:'素白',tag:'护眼',en:'Plain White · 护眼',bg:'#F5F6F8',bg2:'#F0F2F5',accent:'#1C76DA',accent2:'#4C9BE8',text:'#20242A',
    swatches:['#F5F6F8','#FFFFFF','#F0F2F5','#1C76DA','#4C9BE8','#20242A']},
  {id:'deep-blue-black',name:'星海',tag:'标准',en:'Star Sea · 标准',bg:'#0A0E1A',bg2:'#161C2C',accent:'#3B82F6',accent2:'#00D4FF',text:'#E8EDF5',
    swatches:['#0A0E1A','#0F1420','#161C2C','#3B82F6','#00D4FF','#E8EDF5']},
  {id:'obsidian-amber',name:'琥珀',tag:'标准',en:'Amber · 标准',bg:'#14100A',bg2:'#221A0E',accent:'#F59E0B',accent2:'#FF8C42',text:'#F5E6D3',
    swatches:['#14100A','#1A1408','#221A0E','#F59E0B','#FF8C42','#F5E6D3']},
  {id:'aurora-cyan',name:'极光',tag:'标准',en:'Aurora · 标准',bg:'#050F0D',bg2:'#0E221C',accent:'#10B981',accent2:'#14E8A0',text:'#D4F5E8',
    swatches:['#050F0D','#0A1A16','#0E221C','#10B981','#14E8A0','#D4F5E8']},
  {id:'daylight-white',name:'晴空',tag:'标准',en:'Clear Sky · 标准',bg:'#F0F2F5',bg2:'#E8EBF0',accent:'#2563EB',accent2:'#06B6D4',text:'#1A2332',
    swatches:['#F0F2F5','#FFFFFF','#E8EBF0','#2563EB','#06B6D4','#1A2332']},
];'''
s2 = re.sub(r'(?s)const THEMES=\[.*?\];', lambda m: THEMES_NEW, s2)

# 5) 主题卡片 pv-ico 动态芯片
CARD_TOP = '''<div class="pv-ico"><svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
        <rect x="0" y="0" width="100" height="100" rx="22" fill="${t.bg}"/>
        <g stroke="${t.accent2}" stroke-width="1.6" stroke-linecap="round">'''
CARD_MID = '''</g>
        <rect x="31" y="31" width="38" height="38" rx="8" fill="${t.accent}" stroke="${t.accent2}" stroke-width="1.6"/>
        <g stroke="${t.accent2}" stroke-width="1.3" opacity=".85">'''
CARD_END = '''</g>
        <circle cx="50" cy="42" r="2.4" fill="${t.accent2}"/>
        <circle cx="50" cy="58" r="2.4" fill="${t.accent2}"/>
        <circle cx="42" cy="50" r="2.4" fill="${t.accent2}"/>
        <circle cx="58" cy="50" r="2.4" fill="${t.accent2}"/>
        <circle cx="50" cy="50" r="4.4" fill="${t.accent2}"/>
        <polygon points="75,17.5 76.7,21.3 80.5,23 76.7,24.7 75,28.5 73.3,24.7 69.5,23 73.3,21.3" fill="${t.accent2}"/>
      </svg></div>'''
CARD_SVG = CARD_TOP + PINS + CARD_MID + LINKS + CARD_END
s2 = re.sub(r'(?s)<div class="pv-ico"><svg.*?</svg></div>', lambda m: CARD_SVG, s2)

# 6) 文案
s2 = s2.replace(
    '外层 <span class="k">C 形磁盘弧线</span> 开口朝下，代表磁盘空间与守护环；中心 <span class="k">六边形神经网络核心</span> 由 1 个中心节点 + 6 个环绕节点 + 连接线构成，代表 AI 引擎。整体传达「<b>AI 守护并管理磁盘空间</b>」。',
    '中心 <span class="k">AI 芯片</span> 由方形芯片主体、四边引脚与内部<span class="k">神经网络节点</span>构成，右上角点缀 AI sparkle 四角星，直观表达「<b>AI 算力</b>」；置于深蓝黑圆角底，兼具专业与科技感。')
s2 = s2.replace('<h2>四款皮肤主题</h2>', '<h2>八款皮肤主题 · 标准 4 + 护眼 4</h2>')
s2 = s2.replace('点击卡片切换全局预览 · 即时记忆', '上排标准（鲜明高对比）· 下排护眼（低饱和柔光）· 点击切换预览')
s2 = s2.replace('<span class="tag">4 款皮肤</span>', '<span class="tag">8 款皮肤</span>')

# 7) 默认主题改为经典
s2 = s2.replace("let saved='deep-blue-black';", "let saved='deep-classic';")
s2 = s2.replace("saved=localStorage.getItem('aispacekeeper-theme')||'deep-blue-black'",
                "saved=localStorage.getItem('aispacekeeper-theme')||'deep-classic'")
s2 = s2.replace("setTheme(THEMES.some(t=>t.id===saved)?saved:'deep-blue-black');",
                "setTheme(THEMES.some(t=>t.id===saved)?saved:'deep-classic');")

open(P, 'w', encoding='utf-8').write(s2)
print('M23.13 before =', count_before, '| after =', s2.count('M23.13'))
print('THEMES ids =', s2.count("id:'"))
print('sparkle =', s2.count('points="75,17.5'))
print('data-theme blocks =', s2.count('[data-theme='))
print('DONE')