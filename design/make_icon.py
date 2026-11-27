# 方案 A · AI 芯片图标 —— 分级简化 + 每尺寸独立渲染 + 手工 ICO 组装
from PIL import Image, ImageDraw, ImageFont
import struct, io, os

try:
    import numpy as np
    HAS_NP = True
except ImportError:
    HAS_NP = False


def grad(size, c1, c2):
    if HAS_NP:
        x = np.linspace(0, 1, size)
        X, Y = np.meshgrid(x, x)
        T = (X + Y) / 2.0
        arr = np.zeros((size, size, 3), np.uint8)
        for i in range(3):
            arr[..., i] = (c1[i] + (c2[i] - c1[i]) * T).astype(np.uint8)
        return Image.fromarray(arr, 'RGB').convert('RGBA')
    img = Image.new('RGBA', (size, size))
    px = img.load()
    for yy in range(size):
        for xx in range(size):
            t = (xx + yy) / (2.0 * size)
            px[xx, yy] = (int(c1[0] + (c2[0] - c1[0]) * t),
                          int(c1[1] + (c2[1] - c1[1]) * t),
                          int(c1[2] + (c2[2] - c1[2]) * t), 255)
    return img


def rounded(img, radius):
    size = img.size[0]
    mask = Image.new('L', (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    out = img.copy()
    out.putalpha(mask)
    return out


def _bg(canvas):
    return rounded(grad(canvas, (27, 42, 74), (10, 18, 40)), max(1, int(round(22 * canvas / 100.0))))


def draw_full(canvas, with_star=True):
    S = canvas / 100.0
    W = lambda v: max(1, int(round(v * S)))
    img = _bg(canvas)
    cw = int(round(38 * S))
    chip = rounded(grad(cw, (45, 95, 200), (23, 45, 110)), W(8))
    img.paste(chip, (W(31), W(31)), chip)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([W(31), W(31), W(69), W(69)], radius=W(8), outline=(96, 165, 250, 255), width=W(1.6))
    pw = W(1.6)
    for yy in (42, 50, 58):
        d.line([(W(31), W(yy)), (W(25), W(yy))], fill=(0, 212, 255, 255), width=pw)
        d.line([(W(69), W(yy)), (W(75), W(yy))], fill=(0, 212, 255, 255), width=pw)
    for xx in (42, 50, 58):
        d.line([(W(xx), W(31)), (W(xx), W(25))], fill=(0, 212, 255, 255), width=pw)
        d.line([(W(xx), W(69)), (W(xx), W(75))], fill=(0, 212, 255, 255), width=pw)
    cx, cy = W(50), W(50)
    nodes = [(50, 42), (50, 58), (42, 50), (58, 50)]
    for nx, ny in nodes:
        d.line([(cx, cy), (W(nx), W(ny))], fill=(125, 211, 252, 255), width=W(1.3))
    for nx, ny in nodes:
        r = W(2.4)
        d.ellipse([W(nx) - r, W(ny) - r, W(nx) + r, W(ny) + r], fill=(125, 211, 252, 255))
    r0 = W(4.4)
    d.ellipse([cx - r0, cy - r0, cx + r0, cy + r0], fill=(0, 212, 255, 255))
    if with_star:
        sx, sy = W(75), W(23)
        R, ri = W(5.5), W(1.7)
        d.polygon([(sx, sy - R), (sx + ri, sy - ri), (sx + R, sy), (sx + ri, sy + ri),
                   (sx, sy + R), (sx - ri, sy + ri), (sx - R, sy), (sx - ri, sy - ri)],
                  fill=(180, 240, 255, 255))
    return img


def draw_mid(canvas):  # 32px：完整去星，引脚加粗
    S = canvas / 100.0
    W = lambda v: max(1, int(round(v * S)))
    img = _bg(canvas)
    cw = int(round(40 * S))
    chip = rounded(grad(cw, (45, 95, 200), (23, 45, 110)), W(8))
    img.paste(chip, (W(30), W(30)), chip)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([W(30), W(30), W(70), W(70)], radius=W(8), outline=(96, 165, 250, 255), width=W(2.2))
    pw = max(2, W(2.2))
    for yy in (40, 50, 60):
        d.line([(W(30), W(yy)), (W(23), W(yy))], fill=(0, 212, 255, 255), width=pw)
        d.line([(W(70), W(yy)), (W(77), W(yy))], fill=(0, 212, 255, 255), width=pw)
    for xx in (40, 60):
        d.line([(W(xx), W(30)), (W(xx), W(23))], fill=(0, 212, 255, 255), width=pw)
        d.line([(W(xx), W(70)), (W(xx), W(77))], fill=(0, 212, 255, 255), width=pw)
    r0 = W(6)
    d.ellipse([W(50) - r0, W(50) - r0, W(50) + r0, W(50) + r0], fill=(0, 212, 255, 255))
    return img


def draw_small(canvas):  # 24px：芯片 + 左右2引脚 + 大中心点
    S = canvas / 100.0
    W = lambda v: max(1, int(round(v * S)))
    img = _bg(canvas)
    cw = int(round(44 * S))
    chip = rounded(grad(cw, (45, 95, 200), (23, 45, 110)), W(9))
    img.paste(chip, (W(28), W(28)), chip)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([W(28), W(28), W(72), W(72)], radius=W(9), outline=(96, 165, 250, 255), width=max(2, W(2.6)))
    for yy in (40, 60):
        d.line([(W(28), W(yy)), (W(19), W(yy))], fill=(0, 212, 255, 255), width=max(2, W(2.6)))
        d.line([(W(72), W(yy)), (W(81), W(yy))], fill=(0, 212, 255, 255), width=max(2, W(2.6)))
    r = W(8)
    d.ellipse([W(50) - r, W(50) - r, W(50) + r, W(50) + r], fill=(0, 212, 255, 255))
    return img


def draw_tiny(canvas):  # 16px：极简，芯片 + 中心点
    S = canvas / 100.0
    W = lambda v: max(1, int(round(v * S)))
    img = _bg(canvas)
    cw = int(round(50 * S))
    chip = rounded(grad(cw, (48, 100, 210), (23, 45, 110)), W(11))
    img.paste(chip, (W(25), W(25)), chip)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([W(25), W(25), W(75), W(75)], radius=W(11), outline=(110, 180, 255, 255), width=max(2, W(3)))
    r = W(10)
    d.ellipse([W(50) - r, W(50) - r, W(50) + r, W(50) + r], fill=(0, 212, 255, 255))
    return img


def render_A(size):
    ss = size * 8
    if size <= 16:
        im = draw_tiny(ss)
    elif size <= 24:
        im = draw_small(ss)
    elif size <= 32:
        im = draw_mid(ss)
    else:
        im = draw_full(ss, with_star=True)
    return im.resize((size, size), Image.LANCZOS)


def build_ico(images):
    pngs = []
    for size, im in images:
        b = io.BytesIO()
        im.save(b, 'PNG')
        pngs.append((size, b.getvalue()))
    count = len(pngs)
    header = struct.pack('<HHH', 0, 1, count)
    offset = 6 + 16 * count
    entries = b''
    data = b''
    for size, png in pngs:
        w = 0 if size >= 256 else size
        h = 0 if size >= 256 else size
        entries += struct.pack('<BBBBHHII', w, h, 0, 0, 1, 32, len(png), offset)
        offset += len(png)
        data += png
    return header + entries + data


SIZES = [16, 24, 32, 48, 64, 128, 256]
imgs = [(s, render_A(s)) for s in SIZES]

ico_path = 'D:/gitee/ai-spaceKeeper/design/AI-SpaceKeeper.ico'
with open(ico_path, 'wb') as f:
    f.write(build_ico(imgs))

render_A(256).convert('RGB').save('D:/gitee/ai-spaceKeeper/design/preview_A_final.png')

# 多尺寸并排预览
gap, margin, label_h = 26, 30, 40
tiles = [(s, im) for s, im in imgs]
W_total = margin * 2 + sum(s for s, _ in tiles) + gap * (len(tiles) - 1)
H_total = margin * 2 + 256 + label_h
board = Image.new('RGBA', (W_total, H_total), (14, 18, 30, 255))
bd = ImageDraw.Draw(board)
try:
    fnt = ImageFont.truetype('C:/Windows/Fonts/msyh.ttc', 22)
except Exception:
    fnt = ImageFont.load_default()
x = margin
for s, t in tiles:
    y = margin + (256 - s)
    board.paste(t, (x, y), t)
    lbl = f'{s}px'
    tw = bd.textlength(lbl, font=fnt)
    bd.text((x + s / 2 - tw / 2, margin + 256 + 8), lbl, font=fnt, fill=(222, 230, 242, 255))
    x += s + gap
board.convert('RGB').save('D:/gitee/ai-spaceKeeper/design/icons_sizes.png')

print('OK ico=%d bytes' % os.path.getsize(ico_path))