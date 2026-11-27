# -*- coding: utf-8 -*-
# 更新 design/index.html 界面预览：紧凑全功能 + 详情展开(体积条形图) + 设置页
import re

P = 'D:/gitee/ai-spaceKeeper/design/index.html'
s = open(P, encoding='utf-8').read()

NEW_CSS = '''
/* ==========================================================
   V2 · 紧凑界面 / 树形表格 / 详情展开 / 设置页
   ========================================================== */
.mock-grid{display:grid;grid-template-columns:1fr;gap:22px}
.mock-block{background:var(--bg-secondary);border:1px solid var(--border-strong);border-radius:var(--radius-md);overflow:hidden;box-shadow:var(--shadow)}
.mock-cap{font-size:12px;color:var(--text-muted);letter-spacing:.4px;padding:10px 14px 8px;background:var(--bg-secondary)}
.mock-cap b{color:var(--text-primary)}

.mbtn{font-family:var(--font-family);font-size:11px;padding:4px 9px;border-radius:var(--radius-sm);border:1px solid var(--border-strong);color:var(--text-secondary);background:var(--bg-tertiary);cursor:pointer;white-space:nowrap;transition:all .15s;display:inline-flex;align-items:center;gap:4px}
.mbtn:hover{color:var(--text-primary);border-color:var(--accent-primary)}
.mbtn.primary{color:#fff;background:var(--accent-primary);border-color:var(--accent-primary)}
.mbtn.danger{color:#fff;background:var(--danger);border-color:var(--danger)}
.mbtn.on{color:#fff;background:var(--accent-primary);border-color:var(--accent-primary)}

.win2-title{display:flex;align-items:center;gap:10px;padding:8px 12px;background:var(--bg-tertiary);border-bottom:1px solid var(--border-strong)}
.win2-title .bar{width:4px;height:24px;border-radius:2px;background:var(--accent-primary);flex:none}
.win2-title .tt{font-size:13px;font-weight:700;display:block;line-height:1.2}
.win2-title .st{font-size:10px;color:var(--text-muted);display:block;margin-top:1px}
.win2-title .sp{margin-left:auto}

.win2-body{display:grid;grid-template-columns:212px 1fr;align-items:stretch}
.win2-side{background:var(--bg-secondary);border-right:1px solid var(--border-subtle);display:flex;flex-direction:column;min-width:0}
.win2-side .hd{padding:9px 12px 6px;display:flex;align-items:center;justify-content:space-between}
.win2-side .hd b{font-size:12px}
.win2-side .hd span{font-size:10px;color:var(--text-muted)}
.win2-side .tb{display:flex;gap:6px;padding:0 10px 8px}
.win2-list{flex:1;overflow:auto;padding:0 6px 8px}
.trow2{display:flex;align-items:center;gap:7px;padding:5px 7px;border-radius:var(--radius-sm);font-size:12px;cursor:pointer}
.trow2:hover{background:var(--bg-tertiary)}
.trow2.sel{background:var(--accent-soft)}
.trow2 .dot{width:7px;height:7px;border-radius:50%;background:var(--text-muted);flex:none}
.trow2.on .dot{background:var(--success)}
.trow2 .nm{flex:1;color:var(--text-primary);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.trow2 .tag2{font-size:9.5px;color:var(--text-muted)}
.trow2 .sc{font-size:10px;color:var(--accent-secondary);opacity:0;border:1px solid var(--border-strong);border-radius:4px;padding:0 6px;background:transparent;cursor:pointer}
.trow2:hover .sc{opacity:1}

.win2-main{display:flex;flex-direction:column;min-width:0;background:var(--bg-primary)}
.win2-stat{display:flex;align-items:center;gap:14px;padding:6px 12px;font-size:11px;color:var(--text-muted);border-bottom:1px solid var(--border-subtle);background:var(--bg-secondary);flex-wrap:wrap}
.win2-stat b{color:var(--text-primary);font-family:var(--font-mono)}
.win2-stat .ok{color:var(--accent-secondary)}
.win2-actions{display:flex;align-items:center;gap:6px;padding:7px 12px;border-bottom:1px solid var(--border-subtle);background:var(--bg-secondary);flex-wrap:wrap}
.win2-actions .grp{display:flex;gap:6px;flex-wrap:wrap}
.win2-actions .sp{flex:1;min-width:12px}

.treegrid{width:100%;border-collapse:collapse;font-size:12px}
.treegrid thead th{text-align:left;font-weight:500;font-size:10px;color:var(--text-muted);padding:6px 8px;background:var(--bg-tertiary);border-bottom:1px solid var(--border-subtle);white-space:nowrap;letter-spacing:.5px}
.treegrid thead th.num{text-align:right}
.treegrid tbody td{padding:5px 8px;border-bottom:1px solid var(--border-subtle);vertical-align:middle;white-space:nowrap;color:var(--text-primary)}
.treegrid tbody tr:hover{background:var(--bg-tertiary)}
.treegrid tbody tr.sel{background:var(--accent-soft)}
.treegrid tr.locked td{opacity:.55}
.treegrid td.name{white-space:normal;word-break:break-all}
.treegrid .tw{display:inline-block;width:14px;color:var(--text-muted);font-size:9px;text-align:center;cursor:pointer}
.treegrid .ind{display:inline-block}
.treegrid .ico{display:inline-block;width:13px;height:13px;border-radius:3px;background:var(--bg-tertiary);border:1px solid var(--border-strong);vertical-align:-2px;margin-right:6px}
.treegrid .mono{font-family:var(--font-mono);color:var(--text-secondary)}
.treegrid td.num{text-align:right;font-family:var(--font-mono);color:var(--text-secondary)}
.treegrid .ck{accent-color:var(--accent-primary);width:14px;height:14px;cursor:pointer}

.win2-detailbar{display:flex;align-items:center;gap:10px;padding:8px 12px;font-size:11.5px;border-top:1px solid var(--border-strong);background:var(--bg-tertiary);color:var(--text-secondary);cursor:pointer;flex-wrap:wrap}
.win2-detailbar .dot{width:8px;height:8px;border-radius:50%;flex:none;background:var(--risk-safe)}
.win2-detailbar b{color:var(--text-primary)}
.win2-detailbar .mono{font-family:var(--font-mono)}
.win2-detailbar .expand{margin-left:auto;font-size:10.5px;color:var(--accent-secondary)}

.detail-open{display:grid;grid-template-columns:1.15fr 1fr;background:var(--bg-secondary);border-top:1px solid var(--border-strong)}
.detail-open .col{padding:14px 16px}
.detail-open .col+.col{border-left:1px solid var(--border-subtle)}
.detail-open h4{font-size:10.5px;color:var(--text-muted);letter-spacing:1px;margin-bottom:8px}
.detail-open .dpath{font-family:var(--font-mono);font-size:11px;color:var(--accent-secondary);margin-bottom:8px;word-break:break-all}
.detail-open p{font-size:11.5px;color:var(--text-secondary);line-height:1.6}
.detail-open .ops{display:flex;gap:6px;margin-top:10px;flex-wrap:wrap}
.vbar{display:flex;flex-direction:column;gap:7px;margin-bottom:8px}
.vbar .r{display:flex;align-items:center;gap:8px;font-size:11px}
.vbar .r span{width:96px;color:var(--text-muted);flex:none;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.vbar .r .track{flex:1;height:8px;border-radius:4px;background:var(--bg-primary);overflow:hidden}
.vbar .r .fill{height:100%;border-radius:4px;background:linear-gradient(90deg,var(--accent-primary),var(--accent-secondary))}
.vbar .r em{font-style:normal;font-family:var(--font-mono);color:var(--text-secondary);width:56px;text-align:right}
.detail-open .tip{font-size:10.5px;color:var(--text-muted);margin-top:4px;padding:8px 10px;border-radius:var(--radius-sm);background:var(--accent-soft);border-left:3px solid var(--accent-primary)}

.dlg-mock{background:var(--bg-secondary);border:1px solid var(--border-strong);border-radius:var(--radius-md);overflow:hidden;box-shadow:var(--shadow);max-width:600px;margin:0 auto}
.dlg-title{display:flex;align-items:center;gap:10px;padding:10px 14px;background:var(--bg-tertiary);border-bottom:1px solid var(--border-strong)}
.dlg-title .ti{width:18px;height:18px;border-radius:4px;background:var(--accent-primary);flex:none}
.dlg-title b{font-size:13px}
.dlg-title .x{margin-left:auto;color:var(--text-muted);cursor:pointer}
.dlg-body{padding:16px 18px;display:flex;flex-direction:column;gap:14px}
.dlg-sec h4{font-size:12px;font-weight:700;margin-bottom:8px;color:var(--text-primary)}
.dlg-sec .row{font-size:12px;color:var(--text-secondary);display:flex;align-items:center;gap:10px;margin-bottom:8px}
.dlg-sec select{font-family:var(--font-family);font-size:12px;padding:4px 8px;border-radius:var(--radius-sm);border:1px solid var(--border-strong);background:var(--bg-tertiary);color:var(--text-primary);min-width:180px}
.dlg-sec .swrow{display:flex;gap:8px;flex-wrap:wrap;align-items:center}
.dlg-sec .sw{width:22px;height:22px;border-radius:6px;border:2px solid transparent;box-shadow:0 0 0 1px var(--border-strong);cursor:pointer;position:relative}
.dlg-sec .sw.on{border-color:var(--accent-primary)}
.dlg-sec .swhint{font-size:10px;color:var(--text-muted);margin-top:4px}
.dlg-sec label{display:flex;align-items:center;gap:8px;font-size:12px;color:var(--text-secondary);margin-bottom:6px;cursor:pointer}
.dlg-sec label input{accent-color:var(--accent-primary);width:14px;height:14px}
.dlg-sec .safe{font-size:11px;color:var(--text-muted);line-height:1.7}
.dlg-foot{display:flex;align-items:center;gap:8px;padding:12px 18px;border-top:1px solid var(--border-subtle);background:var(--bg-tertiary)}
.dlg-foot .sp{flex:1}

@media(max-width:680px){
  .win2-body{grid-template-columns:1fr}
  .win2-side{border-right:none;border-bottom:1px solid var(--border-subtle)}
  .detail-open{grid-template-columns:1fr}
  .detail-open .col+.col{border-left:none;border-top:1px solid var(--border-subtle)}
}
'''

NEW_PREVIEW = r'''<section id="preview">
  <div class="wrap">
    <div class="sec-head">
      <span class="idx">03</span>
      <h2>界面样式 · 紧凑全功能</h2>
      <span class="desc" id="themeIndicator">当前主题：星海</span>
    </div>
    <div class="mock-grid">

      <!-- A 主界面（紧凑全功能，树形表格 + 详情摘要条） -->
      <div class="mock-block">
        <div class="mock-cap"><b>A · 主界面（紧凑版 · 适配 1366×768 笔记本）</b> · 结果区树形表格，详情默认收纳为底部摘要条；功能区一个不少</div>
        <div class="win2-title">
          <span class="bar"></span>
          <span><span class="tt">AI 空间管家</span><span class="st">AI SpaceKeeper · 智能安全分级</span></span>
          <div class="sp"><button class="mbtn">⚙ 设置</button></div>
        </div>
        <div class="win2-body">
          <div class="win2-side">
            <div class="hd"><b>AI 工具</b><span>已安装 5 / 18</span></div>
            <div class="tb"><button class="mbtn">＋ 添加目录</button><button class="mbtn on">显示未安装</button></div>
            <div class="win2-list">
              <div class="trow2 on sel"><span class="dot"></span><span class="nm">Cursor</span><span class="tag2">已安装</span><button class="sc">扫描</button></div>
              <div class="trow2 on"><span class="dot"></span><span class="nm">Trae</span><span class="tag2">已安装</span><button class="sc">扫描</button></div>
              <div class="trow2 on"><span class="dot"></span><span class="nm">WorkBuddy</span><span class="tag2">已安装</span><button class="sc">扫描</button></div>
              <div class="trow2 on"><span class="dot"></span><span class="nm">通义灵码</span><span class="tag2">已安装</span><button class="sc">扫描</button></div>
              <div class="trow2 on"><span class="dot"></span><span class="nm">GitHub Copilot</span><span class="tag2">已安装</span><button class="sc">扫描</button></div>
              <div class="trow2"><span class="dot"></span><span class="nm">Codeium</span><span class="tag2">未安装</span><button class="sc">扫描</button></div>
              <div class="trow2"><span class="dot"></span><span class="nm">Amazon CodeWhisperer</span><span class="tag2">未安装</span><button class="sc">扫描</button></div>
              <div class="trow2"><span class="dot"></span><span class="nm">Tabnine</span><span class="tag2">未安装</span><button class="sc">扫描</button></div>
              <div class="trow2"><span class="dot"></span><span class="nm">＋ 自定义目录…</span><span class="tag2">右键可移除</span><button class="sc">扫描</button></div>
            </div>
          </div>
          <div class="win2-main">
            <div class="win2-stat">
              <span>已扫描 <b>4</b> 项</span>
              <span>可释放 <b>1.58 GB</b></span>
              <span>风险项 <b>2</b></span>
              <span class="ok">已锁定 <b class="ok">1</b></span>
            </div>
            <div class="win2-actions">
              <div class="grp">
                <button class="mbtn primary">▶ 扫描全部</button>
                <button class="mbtn danger">■ 停止</button>
                <button class="mbtn">仅选可清理</button>
                <button class="mbtn">全选 / 反选</button>
                <button class="mbtn">展开全部</button>
                <button class="mbtn">只看关联</button>
              </div>
              <span class="sp"></span>
              <div class="grp">
                <button class="mbtn">操作记录</button>
                <button class="mbtn danger">清理选中</button>
              </div>
            </div>
            <table class="treegrid">
              <thead><tr><th style="width:34px">选</th><th>路径 / 名称</th><th class="num" style="width:78px">体积</th><th style="width:82px">修改</th><th style="width:92px">风险</th></tr></thead>
              <tbody>
                <tr><td><input class="ck" type="checkbox" checked></td><td class="name"><span class="tw">▾</span><span class="ico"></span>Cursor</td><td class="num">1.20 GB</td><td class="mono">2 小时前</td><td><span class="risk safe">可安全清理</span></td></tr>
                <tr class="sel"><td><input class="ck" type="checkbox" checked></td><td class="name"><span class="ind" style="width:14px"></span>├ Workspace\Storage</td><td class="num">936 MB</td><td class="mono">2 小时前</td><td><span class="risk safe">可安全清理</span></td></tr>
                <tr><td><input class="ck" type="checkbox" checked></td><td class="name"><span class="ind" style="width:14px"></span>├ History</td><td class="num">264 MB</td><td class="mono">昨天</td><td><span class="risk confirm">建议确认</span></td></tr>
                <tr><td><input class="ck" type="checkbox"></td><td class="name"><span class="ind" style="width:14px"></span>├ sessions</td><td class="num">168 MB</td><td class="mono">今天</td><td><span class="risk notice">需要留意</span></td></tr>
                <tr class="locked"><td><input class="ck" type="checkbox" disabled></td><td class="name"><span class="ind" style="width:14px"></span>└ globalStorage</td><td class="num">120 MB</td><td class="mono">3 天前</td><td><span class="risk danger">请勿删除</span></td></tr>
                <tr><td><input class="ck" type="checkbox" checked></td><td class="name"><span class="tw">▸</span><span class="ico"></span>Trae</td><td class="num">612 MB</td><td class="mono">5 小时前</td><td><span class="risk safe">可安全清理</span></td></tr>
                <tr><td><input class="ck" type="checkbox" checked></td><td class="name"><span class="tw">▸</span><span class="ico"></span>通义灵码</td><td class="num">214 MB</td><td class="mono">昨天</td><td><span class="risk confirm">建议确认</span></td></tr>
              </tbody>
            </table>
            <div class="win2-detailbar">
              <span class="dot"></span>
              <span><b>Workspace\Storage</b> · 可安全清理 · <span class="mono">936 MB</span> · 已转移联接自动跳过</span>
              <span class="expand">双击展开详情 ▾</span>
            </div>
          </div>
        </div>
        <div class="win-statusbar" style="padding:6px 12px">
          <div class="s-item">就绪 · F5 快速扫描</div>
          <div class="s-item" style="color:var(--accent-secondary)">▮▮▮▯▯ 扫描中 3/8</div>
          <div class="right">Data\logs\operations.jsonl</div>
        </div>
      </div>

      <!-- B 详情展开（体积构成条形图 + 操作） -->
      <div class="mock-block">
        <div class="mock-cap"><b>B · 详情展开态</b> · 双击行展开；左侧深度分析 + 右侧「体积构成」条形图 + 转移/占用/打开等操作</div>
        <div class="win2-main" style="background:var(--bg-primary)">
          <div class="win2-detailbar">
            <span class="dot"></span>
            <span><b>Workspace\Storage</b> · 可安全清理 · <span class="mono">936 MB</span></span>
            <span class="expand">单击收起 ▴</span>
          </div>
          <div class="detail-open">
            <div class="col">
              <h4>深度分析</h4>
              <div class="dpath">%APPDATA%\Cursor\Workspace\Storage</div>
              <p>该目录为 VS Code 系编辑器的工作区存储区，存放各项目窗口的状态、UI 布局与临时缓存。清理后编辑器会自动重建，不影响代码与配置。</p>
              <div class="ops">
                <button class="mbtn danger">清理选中</button>
                <button class="mbtn">转移目录</button>
                <button class="mbtn">占用检测</button>
                <button class="mbtn">在资源管理器打开</button>
              </div>
            </div>
            <div class="col">
              <h4>体积构成</h4>
              <div class="vbar">
                <div class="r"><span>workspaceStorage</span><div class="track"><div class="fill" style="width:100%"></div></div><em>936 MB</em></div>
                <div class="r"><span>History</span><div class="track"><div class="fill" style="width:28%"></div></div><em>264 MB</em></div>
                <div class="r"><span>sessions</span><div class="track"><div class="fill" style="width:18%"></div></div><em>168 MB</em></div>
                <div class="r"><span>blobs</span><div class="track"><div class="fill" style="width:12%"></div></div><em>108 MB</em></div>
              </div>
              <div class="tip">清理建议：移入回收站可随时还原；已建立目录联接的路径自动跳过。</div>
            </div>
          </div>
        </div>
      </div>

      <!-- C 设置页 -->
      <div class="mock-block">
        <div class="mock-cap"><b>C · 设置页</b> · 皮肤主题（8 款）+ 启动行为 + 数据与安全 + 检测更新/关于</div>
        <div class="dlg-mock">
          <div class="dlg-title"><span class="ti"></span><b>设置</b><span class="x">✕</span></div>
          <div class="dlg-body">
            <div class="dlg-sec">
              <h4>外观 · 皮肤主题</h4>
              <div class="row">主题
                <select>
                  <optgroup label="标准模式 · 鲜明高对比">
                    <option>星海（默认）</option>
                    <option>琥珀</option>
                    <option>极光</option>
                    <option>晴空（浅色）</option>
                  </optgroup>
                  <optgroup label="护眼模式 · 低饱和柔光">
                    <option>墨夜</option>
                    <option>暖檀</option>
                    <option>苔青</option>
                    <option>素白（浅色）</option>
                  </optgroup>
                </select>
              </div>
              <div class="swrow">
                <span class="sw on" style="background:#0A0E1A" title="标准·星海"></span>
                <span class="sw" style="background:#14100A" title="标准·琥珀"></span>
                <span class="sw" style="background:#050F0D" title="标准·极光"></span>
                <span class="sw" style="background:#F0F2F5" title="标准·晴空"></span>
                <span class="sw" style="background:#18181E" title="护眼·墨夜"></span>
                <span class="sw" style="background:#121213" title="护眼·暖檀"></span>
                <span class="sw" style="background:#0F181B" title="护眼·苔青"></span>
                <span class="sw" style="background:#F5F6F8" title="护眼·素白"></span>
              </div>
              <div class="swhint">前 4 为标准模式（鲜明高对比），后 4 为护眼模式（低饱和柔光）</div>
            </div>
            <div class="dlg-sec">
              <h4>启动</h4>
              <label><input type="checkbox" checked>启动后自动扫描全部已安装工具</label>
              <label><input type="checkbox" checked>启动时静默检测更新（仅提示，不自动下载）</label>
            </div>
            <div class="dlg-sec">
              <h4>数据与安全</h4>
              <div class="safe">· 清理默认移入回收站，可随时还原<br>· 全部数据仅在本机处理，不联网上传<br>· 操作记录保存在 Data\logs\operations.jsonl</div>
            </div>
          </div>
          <div class="dlg-foot">
            <button class="mbtn">检测更新</button>
            <button class="mbtn">关于我们</button>
            <span class="sp"></span>
            <button class="mbtn primary">完成</button>
          </div>
        </div>
      </div>

    </div>
  </div>
</section>'''

s = s.replace('</style>', NEW_CSS + '\n</style>', 1)
s = re.sub(r'(?s)<section id="preview">.*?</section>', lambda m: NEW_PREVIEW, s)
s = s.replace(
    '<div class="lab">主题数</div><div class="val">4</div><div class="sub">墨夜 / 暖檀 / 苔青 / 素白</div>',
    '<div class="lab">主题数</div><div class="val">8</div><div class="sub">标准 4（鲜明）+ 护眼 4（低饱和）</div>')

open(P, 'w', encoding='utf-8').write(s)
print('mock-grid css :', s.count('.mock-grid{'))
print('win2-title    :', s.count('win2-title'))
print('treegrid      :', s.count('treegrid'))
print('vbar          :', s.count('class="vbar"'))
print('dlg-mock      :', s.count('dlg-mock'))
print('preview sec   :', s.count('<section id="preview">'))
print('spec 8        :', '标准 4（鲜明）' in s)
print('DONE')