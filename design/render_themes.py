# 读取 themes.json，渲染 8 款主题的迷你 WinForms 界面预览（经典 4 + 设计 4）
import json
from PIL import Image, ImageDraw, ImageFont

with open('D:/gitee/ai-spaceKeeper/design/themes.json', encoding='utf-8-sig') as f:
    THEMES = json.load(f)


def C(t, n, default=(128, 128, 128)):
    v = t.get(n)
    if isinstance(v, list) and len(v) >= 3:
        return (int(v[0]), int(v[1]), int(v[2]))
    return default


try:
    F = ImageFont.truetype('C:/Windows/Fonts/msyh.ttc', 11)
    FS = ImageFont.truetype('C:/Windows/Fonts/msyh.ttc', 10)
    FT = ImageFont.truetype('C:/Windows/Fonts/msyh.ttc', 15)
    FM = ImageFont.truetype('C:/Windows/Fonts/consola.ttf', 10)
except Exception:
    F = FS = FT = FM = ImageFont.load_default()


def draw_mock(t, W=400, H=250):
    img = Image.new('RGB', (W, H), C(t, 'Bg'))
    d = ImageDraw.Draw(img)
    # 标题栏：logo + 名称 + 右侧「空间搬家 / 系统体检 / 设置」（对齐桌面版真实标题栏）
    d.rectangle([0, 0, W, 26], fill=C(t, 'Surface2'))
    d.rounded_rectangle([10, 8, 20, 18], 3, fill=C(t, 'Accent'))
    d.text((26, 6), 'AI 空间管家', font=FS, fill=C(t, 'Text'))
    bx = W - 10
    for label in ('设置', '体检', '搬家'):
        bx -= 46
        d.rounded_rectangle([bx, 6, bx + 40, 20], 4, outline=C(t, 'Border'), fill=C(t, 'Surface'))
        d.text((bx + 8, 7), label, font=FS, fill=C(t, 'Text'))
    # 统计条
    d.rectangle([0, 26, W, 44], fill=C(t, 'Bg'))
    d.text((12, 29), '已扫描 1 项', font=FS, fill=C(t, 'TextDim'))
    d.text((86, 29), '可释放 100.2 MB', font=FS, fill=C(t, 'Accent'))
    d.text((196, 29), '风险项 19', font=FS, fill=C(t, 'TextDim'))
    d.text((258, 29), '危险项禁选 6', font=FS, fill=C(t, 'TextDim'))
    # 操作栏：扫描全部（primary）+ 停止 / 仅选可清理；右侧清理选中（danger）
    d.rectangle([0, 44, W, 70], fill=C(t, 'Surface'))
    d.rounded_rectangle([10, 48, 76, 64], 4, fill=C(t, 'Accent'))
    d.text((17, 51), '扫描全部', font=FS, fill=(255, 255, 255))
    d.rounded_rectangle([82, 48, 118, 64], 4, outline=C(t, 'Danger'), fill=C(t, 'Surface2'))
    d.text((92, 51), '停止', font=FS, fill=C(t, 'Danger'))
    d.rounded_rectangle([124, 48, 192, 64], 4, outline=C(t, 'Border'), fill=C(t, 'Surface2'))
    d.text((130, 51), '仅选可清理', font=FS, fill=C(t, 'Text'))
    d.rounded_rectangle([W - 96, 48, W - 10, 64], 4, outline=C(t, 'Danger'), fill=C(t, 'Surface2'))
    d.text((W - 90, 51), '清理选中 (21)', font=FS, fill=C(t, 'Danger'))
    # 主体：左侧工具列表 + 右侧风险表格
    left = 118
    d.rectangle([0, 70, left, H - 20], fill=C(t, 'Surface'))
    d.text((10, 76), 'AI 工具 · 已安装 8 / 19', font=FS, fill=C(t, 'TextDim'))
    tools = ['WorkBuddy', 'Trae CN (国内版)', 'Trae (国际版)', '通义灵码 Lingma', 'CodeBuddy', 'Claude Code']
    for i, nm in enumerate(tools):
        y = 96 + i * 20
        d.ellipse([10, y + 5, 16, y + 11], fill=C(t, 'Safe'))
        d.text((22, y + 1), nm, font=FS, fill=C(t, 'Text'))
    d.rounded_rectangle([10, 206, 60, 220], 3, outline=C(t, 'Border'))
    d.text((14, 207), '+目录', font=FS, fill=C(t, 'Accent'))
    d.rounded_rectangle([66, 206, 116, 220], 3, outline=C(t, 'Border'))
    d.text((70, 207), '未安装', font=FS, fill=C(t, 'Text'))
    # 右侧表格
    d.rectangle([left + 1, 70, W, H - 20], fill=C(t, 'Bg'))
    d.rectangle([left + 1, 70, W, 88], fill=C(t, 'Surface2'))
    d.text((left + 8, 74), '路径 / 名称', font=FS, fill=C(t, 'TextDim'))
    d.text((W - 52, 74), '风险', font=FS, fill=C(t, 'TextDim'))
    risks = [('Safe', '可安全清理', '.thumbnails'), ('Check', '建议确认', '2797412341517373'),
             ('Danger', '请勿删除', 'builtin'), ('Warn', '需要留意', 'installed-plugins.json')]
    for i, (rk, label, path) in enumerate(risks):
        y = 92 + i * 30
        d.rectangle([left + 1, y, W, y + 29], fill=C(t, 'Bg') if i % 2 == 0 else C(t, 'Surface'))
        d.text((left + 8, y + 8), path, font=FM, fill=C(t, 'Text'))
        d.rounded_rectangle([W - 72, y + 7, W - 8, y + 21], 6, fill=C(t, rk))
        d.text((W - 68, y + 8), label, font=FS,
               fill=(20, 20, 20) if rk in ('Check', 'Safe') and sum(C(t, rk)) > 350 else (255, 255, 255))
    # 状态栏
    d.rectangle([0, H - 20, W, H], fill=C(t, 'Surface2'))
    d.text((10, H - 17), '扫描完成：Trae CN (国内版) · 541 条记录', font=FS, fill=C(t, 'TextDim'))
    d.text((W - 148, H - 17), 'Data\\logs\\operations.jsonl', font=FM, fill=C(t, 'TextDim'))
    return img


def main():
    labels = []
    for t in THEMES:
        tag = '设计' if t['id'].endswith('_design') else '经典'
        labels.append((t, f"{t['name']} · {tag}"))

    tileW, tileH = 400, 250
    labelh = 22
    gapx, gapy, margin = 26, 34, 34
    cols, rows = 4, 2
    W = margin * 2 + cols * tileW + (cols - 1) * gapx
    H = margin * 2 + rows * (labelh + tileH) + (rows - 1) * gapy
    board = Image.new('RGB', (W, H), (16, 16, 22))
    bd = ImageDraw.Draw(board)

    for idx, (t, label) in enumerate(labels):
        r, c = divmod(idx, cols)
        x = margin + c * (tileW + gapx)
        y = margin + r * (labelh + tileH + gapy)
        # 标题
        is_design = t['id'].endswith('_design')
        bd.text((x, y), label, font=FT, fill=(180, 240, 255) if is_design else (200, 205, 215))
        if is_design:
            bd.rounded_rectangle([x - 4, y - 2, x + tileW, y + labelh - 2], 5, outline=(60, 120, 180))
        mock = draw_mock(t, tileW, tileH)
        board.paste(mock, (x, y + labelh))

    board.save('D:/gitee/ai-spaceKeeper/design/themes_preview.png')
    print('OK')


main()