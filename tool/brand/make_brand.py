#!/usr/bin/env python3
"""Builds the IB Gaming Hub brand art from real pictures.

Run from ibg_hub/ with numpy, opencv-python-headless and pillow importable:
  python3 tool/brand/make_brand.py

Inputs  (tool/brand/src): dualsense-cobalt-cc0.jpg (a CC0 studio photo of a DualSense), logo-reference.png (the hub picture).
Outputs: assets/brand/controller.png (cut-out photo for the loader), web/brand/logo.png (login lockup),
         web/icons/*.png, web/favicon.png (home-screen and tab icons).
"""
import os
import subprocess
import tempfile

import cv2
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "tool", "brand", "src")
BUILD = os.path.join(ROOT, "tool", "brand", "build")
CHROME = os.path.expanduser("~/.cache/ms-playwright/chromium-1248/chrome-linux64/chrome")
FONT = os.path.join(ROOT, "web", "brand", "orbitron.ttf")
os.makedirs(BUILD, exist_ok=True)


def cut_controller() -> str:
    """Cuts the pad out of its studio photo (colour threshold, then GrabCut for the edge) and saves a trimmed RGBA png."""
    im = cv2.imread(os.path.join(SRC, "dualsense-cobalt-cc0.jpg"))
    h, w = im.shape[:2]
    hsv = cv2.cvtColor(im, cv2.COLOR_BGR2HSV)
    fg = ((hsv[..., 1] > 70) | (hsv[..., 2] < 120)).astype(np.uint8)
    fg = cv2.morphologyEx(fg, cv2.MORPH_CLOSE, np.ones((15, 15), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(fg)
    fg = (lab == 1 + np.argmax(st[1:, 4])).astype(np.uint8)
    cnts, _ = cv2.findContours(fg, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    fg[:] = 0
    cv2.drawContours(fg, cnts, -1, 1, -1)
    mask = np.full((h, w), cv2.GC_PR_BGD, np.uint8)
    mask[cv2.dilate(fg, np.ones((21, 21), np.uint8)) == 0] = cv2.GC_BGD
    mask[fg == 1] = cv2.GC_PR_FGD
    mask[cv2.erode(fg, np.ones((21, 21), np.uint8)) == 1] = cv2.GC_FGD
    small, ms = cv2.resize(im, (w // 2, h // 2)), cv2.resize(mask, (w // 2, h // 2), interpolation=cv2.INTER_NEAREST)
    cv2.grabCut(small, ms, None, np.zeros((1, 65)), np.zeros((1, 65)), 5, cv2.GC_INIT_WITH_MASK)
    a = cv2.resize(np.where((ms == 1) | (ms == 3), 255, 0).astype(np.uint8), (w, h), interpolation=cv2.INTER_LINEAR)
    a = cv2.morphologyEx(a, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats((a > 127).astype(np.uint8))
    a = np.where(lab == 1 + np.argmax(st[1:, 4]), 255, 0).astype(np.uint8)
    # the photo's soft shadow clings to the edge: drop pale grey pixels near the outline
    edge = cv2.distanceTransform((a > 127).astype(np.uint8), cv2.DIST_L2, 5) < 48
    a[edge & (hsv[..., 1] < 70) & (hsv[..., 2] > 95)] = 0
    a = cv2.morphologyEx(a, cv2.MORPH_OPEN, np.ones((7, 7), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats((a > 127).astype(np.uint8))
    a = np.where(lab == 1 + np.argmax(st[1:, 4]), 255, 0).astype(np.uint8)
    a = cv2.GaussianBlur(cv2.erode(a, np.ones((3, 3), np.uint8)), (0, 0), 1.4)
    ys, xs = np.where(a > 8)
    out = np.dstack([im, a])[max(0, ys.min() - 6):ys.max() + 6, max(0, xs.min() - 6):xs.max() + 6]
    out = cv2.resize(out, (760, round(760 * out.shape[0] / out.shape[1])), interpolation=cv2.INTER_AREA)
    path = os.path.join(ROOT, "assets", "brand", "controller.png")
    cv2.imwrite(path, out, [cv2.IMWRITE_PNG_COMPRESSION, 9])
    return path


def clean_hero() -> str:
    """The hub picture without the image-viewer overlays, with its navy backdrop pushed to true black, at 2x."""
    im = cv2.imread(os.path.join(SRC, "logo-reference.png"), cv2.IMREAD_UNCHANGED)[..., :3]
    h, w = im.shape[:2]
    hole = np.zeros((h, w), np.uint8)
    cv2.circle(hole, (37, 267), 21, 255, -1)
    cv2.rectangle(hole, (486, 276), (549, 305), 255, -1)
    im = cv2.inpaint(im, hole, 6, cv2.INPAINT_TELEA)
    im = im[6:h - 6, 6:w - 6]
    h, w = im.shape[:2]
    f = np.clip((im.astype(np.float32) - 20) / (255 - 20), 0, 1) ** 1.04
    d = np.minimum.reduce([np.arange(w)[None, :] + 0 * np.arange(h)[:, None], (w - 1 - np.arange(w))[None, :] + 0 * np.arange(h)[:, None],
                           np.arange(h)[:, None] + 0 * np.arange(w)[None, :], (h - 1 - np.arange(h))[:, None] + 0 * np.arange(w)[None, :]])
    edge = np.clip(d / 16.0, 0, 1)
    f *= (edge * edge * (3 - 2 * edge))[..., None]
    out = cv2.resize((f * 255).astype(np.uint8), (w * 2, h * 2), interpolation=cv2.INTER_LANCZOS4)
    out = cv2.addWeighted(out, 1.35, cv2.GaussianBlur(out, (0, 0), 1.6), -.35, 0)
    path = os.path.join(BUILD, "hero.png")
    cv2.imwrite(path, out)
    return path


def shot(html: str, w: int, h: int, path: str, transparent: bool = False) -> None:
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False) as f:
        f.write(html)
        page = f.name
    subprocess.run([CHROME, "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                    "--virtual-time-budget=3000", f"--default-background-color={'00000000' if transparent else '000000FF'}",
                    f"--screenshot={path}", f"--window-size={w},{h}", f"file://{page}"],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    os.unlink(page)


HEAD = f"""<!doctype html><meta charset=utf-8><style>
@font-face{{font-family:Orb;src:url(file://{FONT});font-weight:400 900}}
*{{box-sizing:border-box;margin:0}} body{{background:#000;overflow:hidden;font-family:Orb,sans-serif;color:#fff}}
.wm{{text-align:center;text-transform:uppercase;line-height:1;white-space:nowrap}}
.wm .a{{font-weight:900;letter-spacing:.07em;transform:skewX(-7deg);display:block;text-shadow:0 0 .55em rgba(70,130,255,.55),0 .04em 0 rgba(0,0,0,.6)}}
.wm .a i{{font-style:normal;background:linear-gradient(180deg,#B8D2FF,#3F73FF 80%);-webkit-background-clip:text;color:transparent;text-shadow:none;filter:drop-shadow(0 0 .35em rgba(60,120,255,.7))}}
.wm .b{{display:flex;align-items:center;justify-content:center;gap:.9em;font-weight:800;font-size:1.12em;letter-spacing:.5em;color:#A9BEFF;margin-top:.42em;padding-left:.5em;text-shadow:0 0 .6em rgba(70,130,255,.6)}}
.wm .b:before,.wm .b:after{{content:"";height:.12em;width:2.8em;border-radius:9px;background:linear-gradient(90deg,transparent,#4C86FF);box-shadow:0 0 .8em #3D74FF}}
.wm .b:after{{transform:scaleX(-1)}}
</style>"""


def wordmark(size: float) -> str:
    return f'<div class="wm" style="font-size:{size}px"><span class="a"><i>IB</i> GAMING</span><span class="b">HUB</span></div>'


def tile(hero: str, size: int, pad: float, rounded: bool) -> str:
    """Square icon: the hub picture on top, the wordmark beneath. pad shrinks the art for maskable safe zones."""
    s = size
    inner = s * (1 - 2 * pad)
    return HEAD + f"""<body style="width:{s}px;height:{s}px;background:#000"><div style="position:absolute;inset:0;background:#000;{'border-radius:%dpx;' % round(s * .225) if rounded else ''}overflow:hidden">
<div style="position:absolute;left:{pad * s}px;top:{pad * s}px;width:{inner}px;height:{inner}px">
<div style="position:absolute;left:-6%;top:3%;width:112%;height:60%;background:url(file://{hero}) 20% 50%/cover no-repeat;-webkit-mask-image:radial-gradient(ellipse 62% 66% at 46% 50%,#000 55%,transparent 100%)"></div>
<div style="position:absolute;left:0;right:0;top:65%">{wordmark(inner * .115)}</div></div></div>"""


def lockup(hero: str) -> str:
    return HEAD + f"""<body style="width:1200px;height:900px;background:#000"><div style="position:absolute;left:0;right:0;top:0;height:560px;background:url(file://{hero}) 50% 40%/auto 100% no-repeat;-webkit-mask-image:radial-gradient(ellipse 62% 64% at 50% 50%,#000 58%,transparent 100%)"></div>
<div style="position:absolute;left:0;right:0;top:572px">{wordmark(96)}</div>"""


def mini(ctrl: str, size: int, rounded: bool, pad: float = 0) -> str:
    """Tab icon: only the real pad on black with a blue glow, because words do not read at 32px."""
    s = size
    return HEAD + f"""<body style="width:{s}px;height:{s}px;background:#000"><div style="position:absolute;inset:0;background:radial-gradient(circle at 50% 62%,rgba(50,110,255,.55),transparent 62%),#000;{'border-radius:%dpx;' % round(s * .225) if rounded else ''}overflow:hidden">
<img src="file://{ctrl}" style="position:absolute;left:{(.11 + pad) * s}px;width:{(.78 - 2 * pad) * s}px;top:{(.5 - (.78 - 2 * pad) * .45) * s}px;filter:drop-shadow(0 {s * .03}px {s * .05}px rgba(0,0,0,.8))"></div>"""


if __name__ == "__main__":
    ctrl, hero = cut_controller(), clean_hero()
    icons = os.path.join(ROOT, "web", "icons")
    for size in (192, 512):
        shot(tile(hero, size, 0, True), size, size, os.path.join(icons, f"Icon-{size}.png"), transparent=True)
        shot(tile(hero, size, .1, False), size, size, os.path.join(icons, f"Icon-maskable-{size}.png"))
    shot(tile(hero, 180, .02, False), 180, 180, os.path.join(icons, "apple-touch-icon.png"))
    shot(mini(ctrl, 64, True), 64, 64, os.path.join(ROOT, "web", "favicon.png"), transparent=True)
    shot(mini(ctrl, 144, True), 144, 144, os.path.join(ROOT, "web", "brand", "mark.png"), transparent=True)
    shot(lockup(hero), 1200, 900, os.path.join(ROOT, "web", "brand", "logo.png"))
    print("done")
