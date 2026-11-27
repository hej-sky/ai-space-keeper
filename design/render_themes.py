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


def draw_mock(t, W=330, H=205):
    img = Image.new('RGB', (W, H), C(t, 'Bg'))
    d = ImageDraw.Draw(img)
    # 标题栏
    d.rectangle([0, 0, W, 24], fill=C(t, 'Surface2'))
    d.rounded_rectangle([10, 7, 20, 17], 3, fill=C(t, 'Accent'))
    d.text((26, 5), 'AI SpaceKeeper', font=FS, fill=C(t, 'Text'))
    # 工具栏
    d.rectangle([0, 24, W, 46], fill=C(t, 'Surface'))
    d.rounded_rectangle([8, 28, 58, 42], 4, fill=C(t, 'AccentBg'))
    d.text((18, 29), '扫描全部', font=FS, fill=(255, 255, 255))
    d.rounded_rectangle([64, 28, 96, 42], 4, outline=C(t, 'Border'), fill=C(t, 'Surface2'))
    d.text((68, 29), '目录', font=FS, fill=C(t, 'Text'))
    # 主体
    left = 96
    # 左侧列表
    d.rectangle([0, 46, left, H - 20], fill=C(t, 'Surface'))
    tools = ['Cursor', 'Trae', '通义灵码', 'WorkBuddy']
    for i, nm in enumerate(tools):
        y = 52 + i * 22
        d.ellipse([7, y + 5, 13, y + 11], fill=C(t, 'Safe') if i < 3 else C(t, 'TextDim'))
        d.text((18, y + 1), nm, font=FS, fill=C(t, 'Text'))
        if i < 3:
            d.rounded_rectangle([left - 34, y + 3, left - 6, y + 14], 3, outline=C(t, 'Border'))
            d.text((left - 31, y + 3), '扫描', font=FS, fill=C(t, 'Accent'))
    # 右侧表格
    d.rectangle([left + 1, 46, W, H - 20], fill=C(t, 'Bg'))
    d.rectangle([left + 1, 46, W, 62], fill=C(t, 'Surface2'))
    d.text((left + 8, 49), '数据目录路径', font=FS, fill=C(t, 'TextDim'))
    d.text((W - 52, 49), '风险', font=FS, fill=C(t, 'TextDim'))
    risks = [('Safe', '可安全清理', 'workspaceStorage'), ('Check', '建议确认', 'History'),
             ('Warn', '需要留意', 'sessions'), ('Danger', '请勿删除', 'globalStorage')]
    for i, (rk, label, path) in enumerate(risks):
        y = 65 + i * 26
        d.rectangle([left + 1, y, W, y + 25], fill=C(t, 'Bg') if i % 2 == 0 else C(t, 'Surface'))
        d.text((left + 8, y + 6), path, font=FM, fill=C(t, 'Text'))
        d.rounded_rectangle([W - 62, y + 5, W - 8, y + 19], 6, fill=C(t, rk))
        d.text((W - 58, y + 6), label, font=FS, fill=(20, 20, 20) if rk in ('Check', 'Safe') and sum(C(t, rk)) > 350 else (255, 255, 255))
    # 状态栏
    d.rectangle([0, H - 20, W, H], fill=C(t, 'Surface2'))
    d.text((8, H - 17), '已扫描 4 项', font=FS, fill=C(t, 'TextDim'))
    d.text((W - 96, H - 17), '可释放 1.58 GB', font=FS, fill=C(t, 'Accent'))
    return img


def main():
    labels = []
    for t in THEMES:
        tag = '设计' if t['id'].endswith('_design') else '经典'
        labels.append((t, f"{t['name']} · {tag}"))

    tileW, tileH = 330, 205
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