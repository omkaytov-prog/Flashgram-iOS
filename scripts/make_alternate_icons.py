#!/usr/bin/env python3
"""Draws the app icons offered in Settings -> Appearance from our own glyph (needs Pillow).

The results are committed in branding/icon/alternate, so the build itself does not run this.

Usage:
  python3 make_alternate_icons.py --branding branding/branding.json
"""
import argparse
import json
import os
import re

from PIL import Image, ImageDraw, ImageFilter

SIDE = 1440  # drawn large and scaled down
SIZES = {'@2x': 120, '@3x': 180}


def color(value):
    value = value.lstrip('#')
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))


def gradient(colors):
    """Top to bottom through all the colors."""
    column = Image.new('RGB', (1, SIDE))
    stops = [color(c) for c in colors]
    for y in range(SIDE):
        position = y / (SIDE - 1) * (len(stops) - 1)
        index = min(int(position), len(stops) - 2)
        part = position - index
        column.putpixel((0, y), tuple(round(a + (b - a) * part) for a, b in zip(stops[index], stops[index + 1])))
    return column.resize((SIDE, SIDE))


def glyph_points(path):
    with open(path, encoding='utf-8') as f:
        svg = f.read()
    data = re.search(r'<path[^>]* d="M([^"Z]+)Z"', svg).group(1)
    return [tuple(float(v) for v in point.split(',')) for point in data.replace('L', ' ').split()]


def glyph_mask(points, scale):
    """The glyph with its rounded outline, centred like in the 1024 px drawing."""
    k = SIDE / 1024 * scale
    place = lambda p: ((p[0] - 512) * k + SIDE / 2, (p[1] - 512) * k + SIDE / 2)
    placed = [place(p) for p in points]
    mask = Image.new('L', (SIDE, SIDE), 0)
    draw = ImageDraw.Draw(mask)
    draw.polygon(placed, fill=255)
    radius = 14 * k
    for a, b in zip(placed, placed[1:] + placed[:1]):
        draw.line([a, b], fill=255, width=round(radius * 2))
        draw.ellipse([a[0] - radius, a[1] - radius, a[0] + radius, a[1] + radius], fill=255)
    return mask


def draw_icon(icon, points):
    background = gradient(icon['background'])
    scale = 1.25
    if 'plate' in icon:
        # Like the main icon: the gradient is a rounded plate on a plain ground.
        plate = Image.new('L', (SIDE, SIDE), 0)
        inset = SIDE * 112 / 1024
        ImageDraw.Draw(plate).rounded_rectangle([inset, inset, SIDE - inset, SIDE - inset], radius=SIDE * 220 / 1024, fill=255)
        ground = Image.new('RGB', (SIDE, SIDE), color(icon['plate']))
        ground.paste(background, (0, 0), plate)
        background = ground
        scale = 1.0
    mask = glyph_mask(points, scale)
    shadow = Image.new('L', (SIDE, SIDE), 0)
    shadow.paste(mask.point(lambda v: v * 60 // 255), (0, SIDE // 90))
    background.paste(Image.new('RGB', (SIDE, SIDE), (0, 0, 0)), (0, 0), shadow.filter(ImageFilter.GaussianBlur(SIDE / 60)))
    background.paste(gradient(icon.get('glyph', ['#FFFFFF', '#FFFFFF'])), (0, 0), mask)
    return background


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--branding', required=True)
    args = parser.parse_args()
    root = os.path.dirname(os.path.dirname(os.path.abspath(args.branding)))
    with open(args.branding, encoding='utf-8') as f:
        icon_cfg = json.load(f)['icon']
    points = glyph_points(os.path.join(root, icon_cfg['glyph_svg']))
    for name, icon in icon_cfg['alternate'].items():
        drawn = draw_icon(icon, points)
        folder = os.path.join(root, icon_cfg['alternate_dir'], name + '.alticon')
        os.makedirs(folder, exist_ok=True)
        for suffix, size in SIZES.items():
            drawn.resize((size, size), Image.LANCZOS).save(os.path.join(folder, name + suffix + '.png'), optimize=True)
        print(name)


if __name__ == '__main__':
    main()
