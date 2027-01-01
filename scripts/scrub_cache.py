#!/usr/bin/env python3
"""Remove everything that contains the API hash from a Bazel disk cache before it is saved.

This repository is public, and a workflow of a fork's pull request can restore its caches. The API hash is compiled into
the app, so the few cache files that hold it (the BuildConfig module, the final binaries, the .ipa) are deleted; Bazel
treats an entry with a missing file as not cached and rebuilds it. The hash itself is never printed.

Usage: TG_API_HASH=... python3 scrub_cache.py --cache DIR [--unused-since FILE]
  --unused-since FILE  also delete files older than FILE: entries this build did not use.
"""
import argparse
import mmap
import multiprocessing
import os
import sys
import zipfile


def zip_contains(path, needle):
    with zipfile.ZipFile(path) as archive:
        for member in archive.infolist():
            tail = b''
            with archive.open(member) as f:
                while True:
                    chunk = f.read(1 << 22)
                    if not chunk:
                        break
                    if needle in tail + chunk:
                        return True
                    tail = chunk[-len(needle):]
    return False


def contains(job):
    path, needle = job
    try:
        if os.path.getsize(path) == 0:
            return path, False
        with open(path, 'rb') as f:
            with mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
                if data.find(needle) != -1:
                    return path, True
                is_zip = data[:4] == b'PK\x03\x04'
        return path, is_zip and zip_contains(path, needle)
    except Exception:
        # What cannot be checked is not published.
        return path, True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--cache', required=True)
    parser.add_argument('--unused-since')
    args = parser.parse_args()

    needle = os.environ.get('TG_API_HASH', '').strip().encode()
    if len(needle) != 32:
        print('scrub_cache: ERROR: TG_API_HASH is missing', file=sys.stderr)
        sys.exit(1)

    limit = os.path.getmtime(args.unused_since) if args.unused_since else None
    paths, unused = [], 0
    for root, _, names in os.walk(args.cache):
        for name in names:
            path = os.path.join(root, name)
            if limit is not None and os.path.getmtime(path) < limit:
                os.remove(path)
                unused += 1
            else:
                paths.append(path)

    removed = 0
    with multiprocessing.Pool() as pool:
        for path, found in pool.imap_unordered(contains, ((p, needle) for p in paths), chunksize=64):
            if found:
                os.remove(path)
                removed += 1
    size = sum(os.path.getsize(p) for p in paths if os.path.exists(p))
    print('scrub_cache: {} files kept ({:.1f} GB), {} with the API hash removed, {} unused removed'.format(
        len(paths) - removed, size / 1e9, removed, unused))
    # The newest cache is the one the next build gets, so that of a build which failed at once must not take its place.
    if os.environ.get('GITHUB_OUTPUT'):
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            output.write('worth_saving={}\n'.format('true' if size > 300e6 else 'false'))


if __name__ == '__main__':
    main()
