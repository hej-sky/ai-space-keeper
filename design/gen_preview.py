# 生成图标候选预览（Pillow 精确绘制，超采样抗锯齿）
from PIL import Image, ImageDraw, ImageFont

try:
    import numpy as np
    HAS_NP = True
except ImportError:
    HAS_NP = False

SS = 1000  # 超采样画布
S = SS / 100.0

def lerp(a, b, t):
    return a + (b - a) * t

def grad(size, c1, c2):
    """对角线性渐变 RGBA"""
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
            px[xx, yy] = (int(lerp(c1[0], c2[0], t)), int(lerp(c1[1], c2[1], t)),
                          int(lerp(c1[2], c2[2], t)), 255)
    return img

def rounded(img, radius):
    size = img.size[0]
    mask = Image.new('L', (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    out = img.copy()
    out.putalpha(mask)
    return out

def bg():
    return rounded(grad(SS, (27, 42, 74), (10, 18, 40)), int(22 * S))

def chip_block(w, c1, c2, radius):
    return rounded(grad(w, c1, c2), radius)

CYAN = (0, 212, 255, 255)
LBLUE = (125, 211, 252, 255)
BORDER = (96, 165, 250, 255)

def icon_A():
    """方案A：AI 芯片（芯片 + 四边引脚 + 内部神经节点）"""
    base = bg()
    chip = chip_block(380, (45, 95, 200), (23, 45, 110), int(8 * S))
    base.paste(chip, (310, 310), chip)
    d = ImageDraw.Draw(base)
    d.rounded_rectangle([310, 310, 690, 690], radius=int(8 * S), outline=BORDER, width=int(1.6 * S))
    pl = 6 * S
    for yy in [420, 500, 580]:
        d.line([(310, yy), (310 - pl, yy)], fill=CYAN, width=int(1.6 * S))
        d.line([(690, yy), (690 + pl, yy)], fill=CYAN, width=int(1.6 * S))
    for xx in [420, 500, 580]:
        d.line([(xx, 310), (xx, 310 - pl)], fill=CYAN, width=int(1.6 * S))
        d.line([(xx, 690), (xx, 690 + pl)], fill=CYAN, width=int(1.6 * S))
    cx = cy = 500
    nodes = [(500, 400), (500, 600), (400, 500), (600, 500)]
    for nx, ny in nodes:
        d.line([(cx, cy), (nx, ny)], fill=LBLUE, width=int(1.3 * S))
    for nx, ny in nodes:
        d.ellipse([nx - 24, ny - 24, nx + 24, ny + 24], fill=LBLUE)
    d.ellipse([cx - 44, cy - 44, cx + 44, cy + 44], fill=CYAN)
    d.ellipse([cx - 72, cy - 72, cx + 72, cy + 72], outline=(0, 212, 255, 80), width=int(1.0 * S))
    return base

def icon_B():
    """方案B：电路大脑（左右半脑轮廓 + 电路节点连线）"""
    base = bg()
    d = ImageDraw.Draw(base)
    # 大脑轮廓（正面，左右对称大圆弧）
    outline = [
        (50, 20), (39, 22), (29, 28), (23, 38), (22, 48), (24, 58),
        (30, 66), (39, 70), (50, 71), (61, 70), (70, 66), (76, 58),
        (78, 48), (77, 38), (71, 28), (61, 22),
    ]
    pts = [(x * S, y * S) for x, y in outline]
    # 轮廓发光填充
    d.polygon(pts, fill=(30, 70, 150, 210), outline=BORDER)
    # 中间裂沟
    d.line([(50 * S, 21 * S), (50 * S, 46 * S)], fill=BORDER, width=int(2.0 * S))
    # 内部脑沟弧线
    d.arc([26 * S, 30 * S, 50 * S, 60 * S], 200, 340, fill=(96, 165, 250, 200), width=int(1.6 * S))
    d.arc([50 * S, 30 * S, 74 * S, 60 * S], 200, 340, fill=(96, 165, 250, 200), width=int(1.6 * S))
    d.arc([30 * S, 44 * S, 50 * S, 68 * S], 200, 330, fill=(96, 165, 250, 180), width=int(1.4 * S))
    d.arc([50 * S, 44 * S, 70 * S, 68 * S], 210, 340, fill=(96, 165, 250, 180), width=int(1.4 * S))
    # 电路节点
    nodes = [(50, 34), (38, 46), (62, 46), (42, 58), (58, 58), (50, 50)]
    links = [((50, 50), (50, 34)), ((50, 50), (38, 46)), ((50, 50), (62, 46)),
             ((38, 46), (42, 58)), ((62, 46), (58, 58))]
    for (ax, ay), (bx, by) in links:
        d.line([(ax * S, ay * S), (bx * S, by * S)], fill=CYAN, width=int(1.2 * S))
    for nx, ny in nodes:
        r = int((4.5 if (nx, ny) == (50, 50) else 2.8) * S)
        d.ellipse([nx * S - r, ny * S - r, nx * S + r, ny * S + r], fill=CYAN)
    return base

def icon_C():
    """方案C：AI 芯片 + 存储层叠（AI + 空间管理融合）"""
    base = bg()
    chip = chip_block(320, (45, 95, 200), (23, 45, 110), int(7 * S))
    base.paste(chip, (340, 110), chip)
    d = ImageDraw.Draw(base)
    d.rounded_rectangle([340, 110, 660, 430], radius=int(7 * S), outline=BORDER, width=int(1.5 * S))
    pl = 5 * S
    for xx in [410, 590]:
        d.line([(xx, 110), (xx, 110 - pl)], fill=CYAN, width=int(1.4 * S))
    for yy in [190, 270, 350]:
        d.line([(340, yy), (340 - pl, yy)], fill=CYAN, width=int(1.4 * S))
        d.line([(660, yy), (660 + pl, yy)], fill=CYAN, width=int(1.4 * S))
    cx, cy = 500, 270
    nodes = [(500, 195), (500, 345), (420, 270), (580, 270)]
    for nx, ny in nodes:
        d.line([(cx, cy), (nx, ny)], fill=LBLUE, width=int(1.2 * S))
    for nx, ny in nodes:
        d.ellipse([nx - 20, ny - 20, nx + 20, ny + 20], fill=LBLUE)
    d.ellipse([cx - 34, cy - 34, cx + 34, cy + 34], fill=CYAN)
    # 存储层叠 3 条
    for yy, w, col in [(510, 60, (0, 200, 235, 255)), (585, 50, (0, 165, 210, 255)), (660, 40, (0, 130, 180, 255))]:
        d.rounded_rectangle([(500 - w / 2) * S, yy * S, (500 + w / 2) * S, (yy + 7) * S],
                            radius=int(3.5 * S), fill=col)
    return base

def main():
    tiles = [icon_A(), icon_B(), icon_C()]
    labels = ['方案 A · AI 芯片', '方案 B · 电路大脑', '方案 C · 芯片+存储']
    out = 320
    tiles = [t.resize((out, out), Image.LANCZOS) for t in tiles]
    gap, margin, label_h = 40, 44, 58
    W = margin * 2 + 3 * out + 2 * gap
    H = margin * 2 + out + label_h
    canvas = Image.new('RGBA', (W, H), (14, 18, 30, 255))
    d2 = ImageDraw.Draw(canvas)
    try:
        font = ImageFont.truetype('C:/Windows/Fonts/msyh.ttc', 32)
    except Exception:
        font = ImageFont.load_default()
    for i, (t, label) in enumerate(zip(tiles, labels)):
        x = margin + i * (out + gap)
        y = margin
        canvas.paste(t, (x, y), t)
        tw = d2.textlength(label, font=font)
        d2.text((x + (out - tw) / 2, y + out + 14), label, font=font, fill=(222, 230, 242, 255))
    canvas.convert('RGB').save('D:/gitee/ai-spaceKeeper/design/icons_compare.png')
    # 另存各方案大图
    tiles_full = [icon_A(), icon_B(), icon_C()]
    names = ['A_chip', 'B_brain', 'C_fusion']
    for t, nm in zip(tiles_full, names):
        t.resize((256, 256), Image.LANCZOS).convert('RGB').save(f'D:/gitee/ai-spaceKeeper/design/preview_{nm}.png')
    print('OK')

main()