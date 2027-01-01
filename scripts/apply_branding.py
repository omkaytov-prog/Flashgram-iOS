#!/usr/bin/env python3
"""Apply Flashgram branding to a checkout of the official Telegram-iOS source.

Changes (all checked, the script stops if the source does not look as expected):
  1. App display name in Telegram/BUILD (the two CFBundleDisplayName entries).
  2. Replaces the alternate app icons (they are Telegram logos) with our own.
  3. Replaces the main app icon (Telegram.icon) with our own glyph, shape and colors.
  4. Replaces the word "Telegram" in the permission texts (InfoPlist.strings).

Usage:
  python3 apply_branding.py --src /path/to/Telegram-iOS --branding branding/branding.json
"""
import argparse
import json
import os
import re
import shutil
import sys
from xml.sax.saxutils import escape


def fail(message):
    print('apply_branding: ERROR: ' + message, file=sys.stderr)
    sys.exit(1)


def load_branding(path):
    with open(path, encoding='utf-8') as f:
        data = json.load(f)
    name = data.get('app_name', '').strip()
    if not name or len(name) > 30:
        fail('app_name must be 1-30 characters')
    if re.search(r'[<>&"\\\n]', name):
        fail('app_name must not contain < > & " \\ or line breaks')
    if 'telegram' in name.lower():
        fail('app_name must not contain the word Telegram (Telegram API terms)')
    return data


def patch_build_file(build_path, app_name, alternate_icons):
    with open(build_path, encoding='utf-8') as f:
        text = f.read()

    pattern = re.compile(r'(<key>CFBundleDisplayName</key>\s*<string>)Telegram(</string>)')
    text, count = pattern.subn(lambda m: m.group(1) + escape(app_name) + m.group(2), text)
    if count != 2:
        fail('expected 2 CFBundleDisplayName entries in Telegram/BUILD, found {}'.format(count))

    alt_pattern = re.compile(r'alternate_icon_folders = \[[^\]]*\]', re.S)
    folders = 'alternate_icon_folders = [\n' + ''.join('    "{}",\n'.format(name) for name in alternate_icons) + ']'
    text, alt_count = alt_pattern.subn(lambda m: folders, text, count=1)
    if alt_count != 1:
        fail('alternate_icon_folders list not found in Telegram/BUILD')

    with open(build_path, 'w', encoding='utf-8') as f:
        f.write(text)
    print('apply_branding: display name set, {} alternate icons'.format(len(alternate_icons)))


def patch_icon(src, repo_root, icon_cfg):
    icon_dir = os.path.join(src, 'Telegram', 'Telegram-iOS', 'Telegram.icon')
    assets = os.path.join(icon_dir, 'Assets')
    icon_json_path = os.path.join(icon_dir, 'icon.json')
    for p in (os.path.join(assets, 'Plane.svg'), os.path.join(assets, 'Oval.svg'), icon_json_path):
        if not os.path.isfile(p):
            fail('missing ' + p)

    # Keep the upstream file names, so icon.json and the BUILD glob stay valid.
    shutil.copyfile(os.path.join(repo_root, icon_cfg['glyph_svg']), os.path.join(assets, 'Plane.svg'))
    shutil.copyfile(os.path.join(repo_root, icon_cfg['background_svg']), os.path.join(assets, 'Oval.svg'))

    with open(icon_json_path, encoding='utf-8') as f:
        icon = json.load(f)

    background_layer = None
    for group in icon.get('groups', []):
        for layer in group.get('layers', []):
            if layer.get('image-name') == 'Oval.svg':
                background_layer = layer
    if background_layer is None:
        fail('background layer (Oval.svg) not found in icon.json')

    background_layer['fill-specializations'] = [
        {'value': {'linear-gradient': [icon_cfg['gradient_top'], icon_cfg['gradient_bottom']]}},
        {'appearance': 'dark', 'value': {'automatic-gradient': icon_cfg['dark_color']}},
    ]
    with open(icon_json_path, 'w', encoding='utf-8') as f:
        json.dump(icon, f, indent=2)
    print('apply_branding: app icon replaced')


def copy_alternate_icons(src, repo_root, icon_cfg):
    names = list(icon_cfg['alternate'])
    for name in names:
        if not re.fullmatch(r'[A-Za-z0-9]+', name):
            fail('bad icon name ' + name)
        folder = name + '.alticon'
        source = os.path.join(repo_root, icon_cfg['alternate_dir'], folder)
        for suffix in ('@2x', '@3x'):
            if not os.path.isfile(os.path.join(source, name + suffix + '.png')):
                fail('missing {}{}.png, run scripts/make_alternate_icons.py'.format(name, suffix))
        shutil.copytree(source, os.path.join(src, 'Telegram', 'Telegram-iOS', folder), dirs_exist_ok=True)
    return names


def read_strings(path):
    raw = open(path, 'rb').read()
    for enc in ('utf-8', 'utf-16'):
        try:
            return raw.decode(enc), enc
        except UnicodeDecodeError:
            continue
    fail('cannot decode ' + path)


def patch_permission_texts(src, app_name):
    base = os.path.join(src, 'Telegram', 'Telegram-iOS')
    changed = 0
    for entry in sorted(os.listdir(base)):
        if not entry.endswith('.lproj'):
            continue
        path = os.path.join(base, entry, 'InfoPlist.strings')
        if not os.path.isfile(path):
            continue
        text, enc = read_strings(path)
        new_text = re.sub(r'\bTelegram\b', app_name.replace('\\', ''), text)
        if new_text != text:
            with open(path, 'w', encoding=enc) as f:
                f.write(new_text)
            changed += 1
    print('apply_branding: permission texts updated in {} languages'.format(changed))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--src', required=True, help='Telegram-iOS source directory')
    parser.add_argument('--branding', required=True, help='path to branding.json')
    args = parser.parse_args()

    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(args.branding)))
    branding = load_branding(args.branding)
    build_path = os.path.join(args.src, 'Telegram', 'BUILD')
    if not os.path.isfile(build_path):
        fail('not a Telegram-iOS checkout: ' + args.src)

    alternate_icons = copy_alternate_icons(args.src, repo_root, branding['icon'])
    patch_build_file(build_path, branding['app_name'], alternate_icons)
    patch_icon(args.src, repo_root, branding['icon'])
    patch_permission_texts(args.src, branding['app_name'])
    print('apply_branding: done for "{}"'.format(branding['app_name']))


if __name__ == '__main__':
    main()
