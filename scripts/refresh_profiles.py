#!/usr/bin/env python3
"""Refresh the bundled fake-codesigning provisioning profiles in a Telegram-iOS checkout.

The profiles checked into the upstream source carry a fixed ExpirationDate that is now in
the past, so rules_apple's entitlements/plisttool step fails the build with
"provisioning profile ExpirationDate ... is in the past". The bundled self-signed
certificate itself is still valid (years out), so we only need to push each profile's
ExpirationDate into the future and re-sign it with that same certificate.

macOS only: uses `security` and `plutil`. Run it after downloading the source and before
the build:

  python3 refresh_profiles.py --src /path/to/Telegram-iOS
"""
import argparse
import datetime
import os
import re
import subprocess
import sys
import tempfile

KEYCHAIN = 'flashgram-refresh.keychain'
KEYCHAIN_PASSWORD = 'temp123'


def run(args, check=True):
    return subprocess.run(args, check=check, capture_output=True, text=True)


def setup_keychain(p12_path):
    subprocess.run(['security', 'delete-keychain', KEYCHAIN], capture_output=True)
    run(['security', 'create-keychain', '-p', KEYCHAIN_PASSWORD, KEYCHAIN])
    existing = run(['security', 'list-keychains', '-d', 'user']).stdout
    run(['security', 'list-keychains', '-d', 'user', '-s', KEYCHAIN] + existing.replace('"', '').split())
    run(['security', 'set-keychain-settings', KEYCHAIN])
    run(['security', 'unlock-keychain', '-p', KEYCHAIN_PASSWORD, KEYCHAIN])
    run(['security', 'import', p12_path, '-k', KEYCHAIN, '-P', '',
         '-T', '/usr/bin/codesign', '-T', '/usr/bin/security'])
    run(['security', 'set-key-partition-list', '-S', 'apple-tool:,apple:',
         '-k', KEYCHAIN_PASSWORD, KEYCHAIN])


def find_identity():
    # Not `-v`: that lists only policy-valid identities, which excludes a self-signed cert.
    output = run(['security', 'find-identity', KEYCHAIN], check=False).stdout
    match = re.search(r'"([^"]+)"', output)
    if match:
        return match.group(1)
    # Fallback: read the common name straight off the certificate in the keychain.
    certs = run(['security', 'find-certificate', '-a', '-p', KEYCHAIN], check=False).stdout
    if certs.strip():
        tmp = tempfile.mktemp(suffix='.pem')
        with open(tmp, 'w') as handle:
            handle.write(certs)
        subj = run(['openssl', 'x509', '-in', tmp, '-noout', '-subject'], check=False).stdout
        os.unlink(tmp)
        cn = re.search(r'CN ?= ?([^,/\n]+)', subj)
        if cn:
            return cn.group(1).strip()
    return None


def refresh_profile(path, identity, iso_expiration):
    decoded = run(['security', 'cms', '-D', '-i', path]).stdout
    tmp = tempfile.mktemp(suffix='.plist')
    with open(tmp, 'w') as handle:
        handle.write(decoded)
    # Push the expiration into the future; the self-signed cert is still valid for years.
    run(['plutil', '-replace', 'ExpirationDate', '-date', iso_expiration, tmp])
    # Re-sign with the same bundled identity so the profile stays consistent.
    run(['security', 'cms', '-S', '-k', KEYCHAIN, '-N', identity, '-i', tmp, '-o', path])
    os.unlink(tmp)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--src', required=True, help='Telegram-iOS source directory')
    parser.add_argument('--years', type=int, default=10, help='Years until expiration')
    args = parser.parse_args()

    base = os.path.join(args.src, 'build-system', 'fake-codesigning')
    certs = os.path.join(base, 'certs')
    profiles = os.path.join(base, 'profiles')
    p12 = os.path.join(certs, 'SelfSigned.p12')
    if not os.path.isfile(p12):
        print('refresh_profiles: ERROR: missing ' + p12, file=sys.stderr)
        sys.exit(1)

    expiration = datetime.datetime.utcnow() + datetime.timedelta(days=365 * args.years)
    iso_expiration = expiration.strftime('%Y-%m-%dT%H:%M:%SZ')

    setup_keychain(p12)
    try:
        identity = find_identity()
        if not identity:
            print('refresh_profiles: find-identity output:\n' + run(['security', 'find-identity', KEYCHAIN], check=False).stdout, file=sys.stderr)
            print('refresh_profiles: ERROR: no signing identity in keychain', file=sys.stderr)
            sys.exit(1)
        print('refresh_profiles: identity "{}", ExpirationDate -> {}'.format(identity, iso_expiration))
        count = 0
        for name in sorted(os.listdir(profiles)):
            if name.endswith('.mobileprovision'):
                refresh_profile(os.path.join(profiles, name), identity, iso_expiration)
                print('refresh_profiles: refreshed ' + name)
                count += 1
        print('refresh_profiles: done, {} profiles'.format(count))
    finally:
        subprocess.run(['security', 'delete-keychain', KEYCHAIN], capture_output=True)


if __name__ == '__main__':
    main()
