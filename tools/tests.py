#!/usr/bin/env python3
"""Run the tests, quietly, and only when the tree changed since the last pass.

    python tools/tests.py               all tests, skipped if this tree already passed
    python tools/tests.py --force       all tests, even so
    python tools/tests.py pit caution   only files whose name contains a word (no pass recorded)
    python tools/tests.py -j 2          at most two at a time (default: half the cores, up to 6)

tests/*_test.lua run with Lua, tests/*_test.js (the panel's own code) with Node.
Prints failures and one summary line. A full pass records a fingerprint of
every file git sees (tracked and untracked, not ignored) in the git dir, so
release.py and deploy.py skip a suite that already passed for the same tree.

The fingerprint leaves out what a release rewrites (CHANGELOG.md, changes/,
package/) and masks the version stamps: wiring_test only checks that they agree,
and release.py sets them all at once.

The files run side by side, each worker in its own copy of the tree with an empty
Resources/ per test: server tests read back the Data folder an earlier one wrote.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from queue import Empty, Queue

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Never read by a test. Everything else is in the fingerprint, so a test that
# starts reading a new file is still covered.
NOT_INPUTS = ('CHANGELOG.md', 'changes/', 'package/', '.claude/', 'site/')

# Longest first, or the run waits for it at the end.
FIRST = 'stress_test.lua'
# A time budget: always after the others, with the machine to itself.
ALONE = 'race_bench_test.lua'
# Measured in seconds, so one that fails beside the others is run again alone.
TIMED = (FIRST, ALONE)
TIMEOUT = 600


def git(*args):
    return subprocess.run(['git', *args], cwd=ROOT, capture_output=True,
                          text=True, check=True).stdout


def record_path():
    return os.path.join(ROOT, git('rev-parse', '--git-path', 'prm-tests-passed').strip())


def tree():
    """Every file git sees (tracked and untracked, not ignored) that is there."""
    names = git('ls-files', '-z', '-co', '--exclude-standard').split('\0')
    return sorted(n for n in set(names) if n and os.path.isfile(os.path.join(ROOT, n)))


def fingerprint():
    from release import STAMPS  # lazy: release.py imports this module
    stamps = {p: re.compile(rx, re.M) for p, rx, _ in STAMPS}
    h = hashlib.sha256()
    for name in tree():
        if name.startswith(NOT_INPUTS):
            continue
        with open(os.path.join(ROOT, name), 'rb') as f:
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


def names():
    return sorted(f for f in os.listdir(os.path.join(ROOT, 'tests')) if f.endswith(('_test.lua', '_test.js')))


def failures(r):
    """What to print for a file that failed, or None."""
    out = (r.stdout + r.stderr).splitlines()
    bad = [l for l in out if l.startswith('FAIL')]
    return (bad or out[-5:])[:5] if r.returncode != 0 or bad else None


def outputs(tests, jobs=None):
    """Run test files side by side. {name: finished process}."""
    lua = find_lua()
    if not lua:
        sys.exit('tests: no lua on PATH')
    node = shutil.which('node')
    if not node and any(t.endswith('.js') for t in tests):
        sys.exit('tests: no node on PATH, which the panel tests need')
    jobs = min(jobs or min(6, (os.cpu_count() or 2) // 2), len(tests)) or 1
    files = tree()
    # The copies have no .git: their `git ls-files` asks this one about them.
    base = dict(os.environ, GIT_DIR=git('rev-parse', '--absolute-git-dir').strip(), GIT_OPTIONAL_LOCKS='0')
    done, queue = {}, Queue()
    for t in sorted(tests, key=lambda t: (t != FIRST, t)):
        if t != ALONE:
            queue.put(t)

    def one(copy, t):
        shutil.rmtree(os.path.join(copy, 'Resources'), ignore_errors=True)
        cmd = [node if t.endswith('.js') else lua, 'tests/' + t]
        try:
            done[t] = subprocess.run(cmd, cwd=copy, env=dict(base, GIT_WORK_TREE=copy), capture_output=True,
                                     text=True, encoding='utf-8', errors='replace', timeout=TIMEOUT)
        except subprocess.TimeoutExpired:
            done[t] = subprocess.CompletedProcess(cmd, 1, '', 'still running after %d s' % TIMEOUT)

    def worker(copy):
        for name in files:
            dest = os.path.join(copy, name)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            shutil.copyfile(os.path.join(ROOT, name), dest)
        while True:
            try:
                t = queue.get_nowait()
            except Empty:
                return
            one(copy, t)

    top = os.path.realpath(tempfile.mkdtemp(prefix='prm-tests-'))
    try:
        copies = [os.path.join(top, str(i)) for i in range(jobs)]
        with ThreadPoolExecutor(jobs) as pool:
            list(pool.map(worker, copies))
        for t in TIMED:
            if t in tests and (t not in done or failures(done[t])):
                one(copies[0], t)
    finally:
        shutil.rmtree(top, ignore_errors=True)
    return done


def run(words=None, jobs=None):
    """Run the matching test files. Returns (count, failed names)."""
    tests = names()
    if words:
        tests = [t for t in tests if any(w in t for w in words)]
        if not tests:
            sys.exit('tests: no test file matches ' + ' '.join(words))
    t0 = time.time()
    done = outputs(tests, jobs)
    failed = [t for t in tests if failures(done[t])]
    for t in failed:
        print('FAILED ' + t)
        for l in failures(done[t]):
            print('    ' + l)
    print('tests: %d of %d files pass (%ds)' % (len(tests) - len(failed), len(tests), time.time() - t0))
    return len(tests), failed


def ensure(force=False, jobs=None):
    """The full suite, unless this tree already passed. True when it passes."""
    fp = fingerprint()
    rec = last_pass()
    if not force and rec.get('fingerprint') == fp:
        print('tests: already passed for this tree (%s files, %s), not rerun'
              % (rec.get('files', '?'), rec.get('when', '?')))
        return True
    count, failed = run(jobs=jobs)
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
    ap.add_argument('-j', '--jobs', type=int, help='how many files to run at a time')
    a = ap.parse_args()
    if a.words:
        return 1 if run(a.words, a.jobs)[1] else 0
    return 0 if ensure(a.force, a.jobs) else 1


if __name__ == '__main__':
    sys.exit(main())
