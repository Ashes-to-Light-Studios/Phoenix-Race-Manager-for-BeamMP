#!/usr/bin/env python3
"""Run the Lua suites, quietly, and only when the tree changed since the last pass.

    python tools/tests.py               all tests, skipped if this tree already passed
    python tools/tests.py --force       all tests, even so
    python tools/tests.py pit caution   only files whose name contains a word (no pass recorded)

Prints failures and one summary line. A full pass records a fingerprint of
every file git sees (tracked and untracked, not ignored) in the git dir, so
release.py and deploy.py skip a suite that already passed for the same tree.

The fingerprint leaves out what a release rewrites (CHANGELOG.md, changes/,
package/) and masks the eight version stamps: wiring_test only checks that
they agree, and release.py sets all eight at once.

Each test starts from an empty Resources/: server tests read back the Data
folder an earlier test wrote, and a second run fails without this.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Never read by a test. Everything else is in the fingerprint, so a test that
# starts reading a new file is still covered.
NOT_INPUTS = ('CHANGELOG.md', 'changes/', 'package/', '.claude/', 'site/')


def git(*args):
    return subprocess.run(['git', *args], cwd=ROOT, capture_output=True,
                          text=True, check=True).stdout


def record_path():
    return os.path.join(ROOT, git('rev-parse', '--git-path', 'prm-tests-passed').strip())


def fingerprint():
    from release import STAMPS  # lazy: release.py imports this module
    stamps = {p: re.compile(rx, re.M) for p, rx, _ in STAMPS}
    names = git('ls-files', '-z', '-co', '--exclude-standard').split('\0')
    h = hashlib.sha256()
    for name in sorted(set(n for n in names if n and not n.startswith(NOT_INPUTS))):
        path = os.path.join(ROOT, name)
        if not os.path.isfile(path):
            continue
        with open(path, 'rb') as f:
            data = f.read()
        if name in stamps:
            text = data.decode('utf-8')
            data = stamps[name].sub(lambda m: m.group(0).replace(m.group(1), 'X'), text).encode('utf-8')
        h.update(name.encode() + b'\0' + hashlib.sha256(data).digest())
    return h.hexdigest()[:20]


def last_pass():
    try:
        with open(record_path(), encoding='utf-8') as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def find_lua():
    return next((shutil.which(n) for n in ('lua', 'lua5.4', 'lua5.3') if shutil.which(n)), None)


def clear_resources():
    shutil.rmtree(os.path.join(ROOT, 'Resources'), ignore_errors=True)


def run(words=None):
    """Run the matching test files. Returns (count, failed names)."""
    lua = find_lua()
    if not lua:
        sys.exit('tests: no lua on PATH')
    tests = sorted(f for f in os.listdir(os.path.join(ROOT, 'tests')) if f.endswith('_test.lua'))
    if words:
        tests = [t for t in tests if any(w in t for w in words)]
        if not tests:
            sys.exit('tests: no test file matches ' + ' '.join(words))
    failed = []
    t0 = time.time()
    for t in tests:
        clear_resources()
        r = subprocess.run([lua, os.path.join('tests', t)], cwd=ROOT, capture_output=True,
                           text=True, encoding='utf-8', errors='replace')
        out = r.stdout + r.stderr
        bad = [l for l in out.splitlines() if l.startswith('FAIL')]
        if r.returncode != 0 or bad:
            failed.append(t)
            print('FAILED ' + t)
            for l in (bad or out.splitlines()[-5:])[:5]:
                print('    ' + l)
    clear_resources()
    print('tests: %d of %d files pass (%ds)' % (len(tests) - len(failed), len(tests), time.time() - t0))
    return len(tests), failed


def ensure(force=False):
    """The full suite, unless this tree already passed. True when it passes."""
    fp = fingerprint()
    rec = last_pass()
    if not force and rec.get('fingerprint') == fp:
        print('tests: already passed for this tree (%s files, %s), not rerun'
              % (rec.get('files', '?'), rec.get('when', '?')))
        return True
    count, failed = run()
    if failed:
        return False
    with open(record_path(), 'w', encoding='utf-8') as f:
        json.dump({'fingerprint': fp, 'files': count,
                   'when': time.strftime('%Y-%m-%d %H:%M')}, f)
    return True


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('words', nargs='*', help='run only test files whose name contains one')
    ap.add_argument('--force', action='store_true', help='rerun even if this tree passed')
    a = ap.parse_args()
    if a.words:
        return 1 if run(a.words)[1] else 0
    return 0 if ensure(a.force) else 1


if __name__ == '__main__':
    sys.exit(main())
