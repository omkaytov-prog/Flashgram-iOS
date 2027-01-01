#!/usr/bin/env python3
"""Turn the Swift optimizer off in Telegram-iOS release builds.

The Xcode 26.6 Swift optimizer crashes on these sources (pass "CopyPropagation"), and the rules offer no setting for
"a release build without it": a global -Onone would also override the few modules that ask for -O themselves. So this
edits the one place in rules_swift (a submodule, hence not a patch) that passes -O for release builds:
  -O                  ->  -Onone
  (new)                   -assert-config Release
The second flag keeps assert() and assertionFailure() out of the app, as in any release build; with -Onone alone they
would stop it. C, C++, Objective-C and Rust code stays optimized, and modules with their own -O keep it.

Usage: python3 adapt_toolchain.py --src /path/to/Telegram-iOS
"""
import argparse
import os
import sys

PATH = 'build-system/bazel-rules/rules_swift/swift/toolchains/config/compile_config.bzl'

OLD = '''            configurators = [add_arg("-O")],
            features = [SWIFT_FEATURE_OPT],
            not_features = [SWIFT_FEATURE_OPT_USES_OSIZE],
        ),
'''
NEW = '''            configurators = [add_arg("-Onone")],
            features = [SWIFT_FEATURE_OPT],
            not_features = [SWIFT_FEATURE_OPT_USES_OSIZE],
        ),
        ActionConfigInfo(
            actions = all_compile_action_names(),
            configurators = [
                add_arg("-Xfrontend", "-assert-config"),
                add_arg("-Xfrontend", "Release"),
            ],
            features = [SWIFT_FEATURE_OPT],
        ),
'''


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--src', required=True)
    path = os.path.join(parser.parse_args().src, PATH)
    with open(path, encoding='utf-8') as f:
        text = f.read()
    if NEW in text:
        print('adapt_toolchain: already done')
        return
    if text.count(OLD) != 1:
        print('adapt_toolchain: ERROR: rules_swift changed, check ' + PATH, file=sys.stderr)
        sys.exit(1)
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text.replace(OLD, NEW))
    print('adapt_toolchain: Swift optimizer off for release builds')


if __name__ == '__main__':
    main()
