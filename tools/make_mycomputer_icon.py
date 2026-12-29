#!/usr/bin/env python3
"""生成「我的电脑」macOS 风格圆角图标（1024 画布 + 全套 appiconset）。"""
import sys, os
from PIL import Image, ImageDraw, ImageFilter

S = 1024            # 画布
SS = 4              # 超采样倍数
BODY = 824          # macOS 图标主体边长
MARGIN = (S - BODY) // 2
RADIUS = int(0.2247 * BODY)   # macOS Big Sur 圆角比例 ≈185.4

BLUE_TOP = (176, 208, 245)
BLUE_BOT = (108, 156, 216)
BEZEL_TOP = (255, 255, 255)
BEZEL_BOT = (206, 214, 226)
SCREEN_TOP = (28, 62, 150)
SCREEN_BOT = (48, 122, 214)
STAND_TOP = (238, 242, 248)
STAND_BOT = (198, 208, 222)
SHINE = (255, 255, 255)


def vgrad(size, top, bot, radius_box=None):
    """竖直渐变，size=(w,h)。"""
    w, h = size
    img = Image.new("RGB", (1, h))
    px = img.load()
    for y in range(h):
        t = y / max(1, h - 1)
        px[0, y] = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3))
    return img.resize((w, h), Image.BICUBIC)


def make_icon() -> Image.Image:
    canvas = Image.new("RGBA", (S * SS, S * SS), (0, 0, 0, 0))
    b = BODY * SS
    m = MARGIN * SS
    r = RADIUS * SS

    # 阴影
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [m, m + int(6 * SS), m + b, m + b + int(6 * SS)], radius=r, fill=(20, 40, 70, 90))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(12 * SS)))

    # 主体：圆角矩形 + 渐变
    grad = vgrad((b, b), BLUE_TOP, BLUE_BOT).convert("RGBA")
    mask = Image.new("L", (b, b), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, b - 1, b - 1], radius=r, fill=255)
    body = Image.new("RGBA", (b, b), (0, 0, 0, 0))
    body.paste(grad, (0, 0), mask)

    body.putalpha(mask)

    # 内描边：顶部一道细白高光，贴近 macOS 原生图标的质感
    edge = Image.new("RGBA", (b, b), (0, 0, 0, 0))
    ed = ImageDraw.Draw(edge)
    ed.rounded_rectangle([int(b * 0.012), int(b * 0.012), b - int(b * 0.012), b - int(b * 0.012)],
                         radius=r, outline=(255, 255, 255, 34), width=int(3 * SS))
    edge.putalpha(Image.composite(edge.getchannel("A"), Image.new("L", (b, b), 0), mask))
    body = Image.alpha_composite(body, edge)

    d = ImageDraw.Draw(body)

    # 显示器几何（以主体 824 空间为基准换算）
    u = b / 824.0
    def sc(v): return int(v * u)

    mon_w, mon_h = sc(560), sc(392)
    mon_x = (b - mon_w) // 2
    mon_y = sc(150)
    bezel_r = sc(26)

    # 显示器外壳
    shell = Image.new("RGBA", (mon_w, mon_h), (0, 0, 0, 0))
    sg = vgrad((mon_w, mon_h), BEZEL_TOP, BEZEL_BOT).convert("RGBA")
    smask = Image.new("L", (mon_w, mon_h), 0)
    ImageDraw.Draw(smask).rounded_rectangle([0, 0, mon_w - 1, mon_h - 1], radius=bezel_r, fill=255)
    shell.paste(sg, (0, 0), smask)
    shell.putalpha(smask)
    body.alpha_composite(shell, (mon_x, mon_y))

    # 屏幕
    pad = sc(16)
    scr_w, scr_h = mon_w - 2 * pad, mon_h - 2 * pad - sc(10)
    scr = Image.new("RGBA", (scr_w, scr_h), (0, 0, 0, 0))
    gg = vgrad((scr_w, scr_h), SCREEN_TOP, SCREEN_BOT).convert("RGBA")
    sm2 = Image.new("L", (scr_w, scr_h), 0)
    ImageDraw.Draw(sm2).rounded_rectangle([0, 0, scr_w - 1, scr_h - 1], radius=sc(12), fill=255)
    scr.paste(gg, (0, 0), sm2)
    # 屏幕斜向高光
    hl = Image.new("RGBA", (scr_w, scr_h), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hl)
    hd.polygon([(0, int(scr_h * 0.62)), (scr_w, int(scr_h * 0.18)),
                (scr_w, int(scr_h * 0.34)), (0, int(scr_h * 0.82))], fill=(255, 255, 255, 30))
    hd.polygon([(0, int(scr_h * 0.86)), (scr_w, int(scr_h * 0.42)),
                (scr_w, int(scr_h * 0.50)), (0, int(scr_h * 0.94))], fill=(255, 255, 255, 22))
    scr = Image.alpha_composite(scr, hl)
    scr.putalpha(sm2)
    body.alpha_composite(scr, (mon_x + pad, mon_y + pad))

    # 支架
    neck_top_w, neck_bot_w = sc(96), sc(150)
    neck_h = sc(74)
    nx = (b - neck_bot_w) // 2
    ny = mon_y + mon_h - sc(4)
    neck = Image.new("RGBA", (neck_bot_w, neck_h), (0, 0, 0, 0))
    ng = vgrad((neck_bot_w, neck_h), STAND_TOP, STAND_BOT).convert("RGBA")
    nm = Image.new("L", (neck_bot_w, neck_h), 0)
    off = (neck_bot_w - neck_top_w) // 2
    ImageDraw.Draw(nm).polygon([(off, 0), (off + neck_top_w, 0),
                                (neck_bot_w, neck_h), (0, neck_h)], fill=255)
    neck.paste(ng, (0, 0), nm)
    neck.putalpha(nm)
    body.alpha_composite(neck, (nx, ny))

    # 底座
    base_w, base_h = sc(330), sc(34)
    bx, by = (b - base_w) // 2, ny + neck_h - sc(6)
    base = Image.new("RGBA", (base_w, base_h), (0, 0, 0, 0))
    bg = vgrad((base_w, base_h), STAND_TOP, STAND_BOT).convert("RGBA")
    bm = Image.new("L", (base_w, base_h), 0)
    ImageDraw.Draw(bm).rounded_rectangle([0, 0, base_w - 1, base_h - 1], radius=base_h // 2, fill=255)
    base.paste(bg, (0, 0), bm)
    base.putalpha(bm)
    body.alpha_composite(base, (bx, by))

    canvas.alpha_composite(body, (m, m))
    return canvas.resize((S, S), Image.LANCZOS)


def write_iconset(icon: Image.Image, outdir: str):
    os.makedirs(outdir, exist_ok=True)
    sizes = {16: ["16x16"], 32: ["16x16@2x", "32x32"], 64: ["32x32@2x"],
             128: ["128x128"], 256: ["128x128@2x", "256x256"],
             512: ["256x256@2x", "512x512"], 1024: ["512x512@2x"]}
    for px, names in sizes.items():
        img = icon.resize((px, px), Image.LANCZOS)
        for n in names:
            img.save(os.path.join(outdir, f"icon_{n}.png"))


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    icon = make_icon()
    icon.save(os.path.join(out, "preview-1024.png"))
    write_iconset(icon, os.path.join(out, "AppIcon.appiconset"))
    print("done")
