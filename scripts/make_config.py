#!/usr/bin/env python3
"""Write the build configuration for an unsigned Flashgram IPA.

Takes upstream build-system/appstore-configuration.json and replaces
api_id and api_hash with the values from the environment variables
TG_API_ID and TG_API_HASH (GitHub Actions Secrets). The values are never printed.

It also turns off iCloud and Siri. Both need entitlements that a free Apple ID
cannot sign, and the app does not survive using them without: with iCloud on,
the first CloudKit call (a backup way to find Telegram's servers, made at launch)
stops the app at once.

bundle_id and team_id stay as upstream on purpose: the build uses the
fake codesigning profiles shipped with Telegram-iOS, which only match them.
The sideloading tool (Sideloadly, AltStore, SideStore) re-signs the IPA
with your Apple ID and gives it your own bundle id.

Usage:
  TG_API_ID=... TG_API_HASH=... python3 make_config.py --src /path/to/Telegram-iOS --out /tmp/config.json
"""
import argparse
import json
import os
import re
import sys


def fail(message):
    print('make_config: ERROR: ' + message, file=sys.stderr)
    sys.exit(1)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--src', required=True)
    parser.add_argument('--out', required=True)
    parser.add_argument('--test-keys', action='store_true',
                        help='compile check only: fake api values, the app cannot log in')
    args = parser.parse_args()

    if args.test_keys:
        api_id = '12345'
        api_hash = '0' * 32
        print('make_config: TEST KEYS, this build is only a compile check')
    else:
        api_id = os.environ.get('TG_API_ID', '').strip()
        api_hash = os.environ.get('TG_API_HASH', '').strip()
    if not re.fullmatch(r'[0-9]{3,12}', api_id):
        fail('secret TG_API_ID is missing or is not a number')
    if not re.fullmatch(r'[0-9a-f]{32}', api_hash):
        fail('secret TG_API_HASH is missing or is not 32 hex characters')

    template_path = os.path.join(args.src, 'build-system', 'appstore-configuration.json')
    with open(template_path, encoding='utf-8') as f:
        config = json.load(f)
    if api_id == config.get('api_id'):
        fail('TG_API_ID is the official Telegram api_id; use your own from my.telegram.org')

    config['api_id'] = api_id
    config['api_hash'] = api_hash
    config['enable_icloud'] = False
    config['enable_siri'] = False

    fd = os.open(args.out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, 'w', encoding='utf-8') as f:
        json.dump(config, f, indent=2)
    print('make_config: configuration written (api values hidden)')


if __name__ == '__main__':
    main()
