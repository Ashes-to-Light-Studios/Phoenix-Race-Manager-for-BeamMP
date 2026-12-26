#!/usr/bin/env python3
"""Cut a release: the version YOU name, on the branch you are on, in ONE commit.

    python tools/release.py 0.28.5 "Short title"
    python tools/release.py 0.28.5 "Short title" -m "What changed, for the log"
    python tools/release.py 0.28.5 "Short title" --dry-run     say what, write nothing
    python tools/release.py 0.28.5 "Short title" --no-commit   leave it for review
    python tools/release.py --check                            print the version every stamp agrees on

Stage the feature work first (git add): it goes into the release commit, so a
feature and its release are one commit, not two. With nothing staged it is a
release-only commit, as before.

Sets the nine build stamps, gathers the changelog (## Unreleased in
CHANGELOG.md plus every changes/*.md, which it deletes) into "## 0.28.5 -
Short title", rebuilds package/ (deploy.py --build-only), runs the suite unless
this tree already passed (tests.py) and commits. Nothing is committed if a test
fails.

Merging that commit to main publishes it: package.yml tags vX.Y.Z on the merge
and releases it. The number is never worked out here: versions are chosen by
hand, jumps included.

Run from anywhere; paths are relative to the repo root.
"""

import argparse
import glob
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Every build stamp. The one list: package.yml checks it with --check, and
# tests/wiring_test.lua reads the paths from here. (path, pattern, format)
STAMPS = [
    ('server/RaceManager/main.lua', r"^local RM_BUILD = '([^']*)'", "local RM_BUILD = '{v}'"),
    ('lua/ge/extensions/raceManager.lua', r"^local RM_BUILD = '([^']*)'", "local RM_BUILD = '{v}'"),
    ('ui/modules/apps/RaceManager/panel/names.js', r"APP_BUILD = '([^']*)';", "APP_BUILD = '{v}';"),
    ('ui/modules/apps/RaceManager/app.json', r'"version": "([^"]*)",', '"version": "{v}",'),
    ('ui/modules/apps/RaceManagerLights/app.json', r'"version": "([^"]*)",', '"version": "{v}",'),
    ('ui/modules/apps/RaceManagerRadar/app.json', r'"version": "([^"]*)",', '"version": "{v}",'),
    ('ui/modules/apps/RaceManagerMap/app.json', r'"version": "([^"]*)",', '"version": "{v}",'),
    ('ui/modules/apps/RaceManagerTires/app.json', r'"version": "([^"]*)",', '"version": "{v}",'),
    ('tools/deploy.py', r"^RELEASE_NAME = 'PhoenixRM-v([^']*)\.zip'", "RELEASE_NAME = 'PhoenixRM-v{v}.zip'"),
]
CHANGELOG = 'CHANGELOG.md'
# One file per branch, so two branches never edit the same lines of
# CHANGELOG.md. Those conflicts are what forced a "merge main" commit before
# a PR could merge.
FRAGMENTS = 'changes'
HEADING_ORDER = ['Added', 'Changed', 'Fixed']


def die(msg):
    print('release: ' + msg, file=sys.stderr)
    sys.exit(1)


def git(*args, check=True):
    r = subprocess.run(['git', *args], cwd=ROOT, capture_output=True, text=True)
    if check and r.returncode != 0:
        die('git ' + ' '.join(args) + ' failed: ' + r.stderr.strip())
    return r.stdout.strip()


# newline='' keeps each file's own line endings.
def read(path):
    with open(os.path.join(ROOT, path), encoding='utf-8', newline='') as f:
        return f.read()


def write(path, text):
    with open(os.path.join(ROOT, path), 'w', encoding='utf-8', newline='') as f:
        f.write(text)


def vkey(v):
    return tuple(int(p) for p in v.split('.'))


def stamped(version):
    """Each stamp's file with the version swapped in. Exactly one match each,
    or the pattern has drifted from the file and package.yml would refuse it."""
    out, current = {}, set()
    for path, pattern, fmt in STAMPS:
        text = read(path)
        rx = re.compile(pattern, re.M)
        hits = rx.findall(text)
        if len(hits) != 1:
            die(f'{path}: expected one version stamp, found {len(hits)}')
        current.add(hits[0])
        out[path] = rx.sub(lambda _m: fmt.format(v=version), text, count=1)
    return out, current


def check():
    """The version all the stamps agree on, or die naming each one."""
    found = {}
    for path, pattern, _ in STAMPS:
        hits = re.findall(pattern, read(path), re.M)
        if len(hits) != 1:
            die(f'{path}: expected one version stamp, found {len(hits)}')
        found[path] = hits[0]
    if len(set(found.values())) != 1:
        die('the build stamps disagree:\n' + '\n'.join(f'  {v}  {p}' for p, v in found.items()))
    return hits[0]


def fragments():
    return sorted(os.path.relpath(f, ROOT).replace(os.sep, '/')
                  for f in glob.glob(os.path.join(ROOT, FRAGMENTS, '*.md'))
                  if os.path.basename(f) != 'README.md')


def trim(lines):
    while lines and not lines[0].strip():
        lines = lines[1:]
    while lines and not lines[-1].strip():
        lines = lines[:-1]
    return lines


def merged(bodies):
    """Changelog bodies as one, entries grouped under their #### headings."""
    pre, heads = [], {}
    for body in bodies:
        cur = None
        for line in body.splitlines():
            m = re.match(r'#### (.+?)\s*$', line)
            if m:
                cur = heads.setdefault(m.group(1), [])
                cur.append([])
            elif cur is not None:
                cur[-1].append(line)
            else:
                pre.append(line)
    parts = ['\n'.join(trim(pre))] if trim(pre) else []
    for h in sorted(heads, key=lambda h: HEADING_ORDER.index(h) if h in HEADING_ORDER else 99):
        lines = [l for chunk in heads[h] for l in trim(chunk)]
        if lines:
            parts.append(f'#### {h}\n\n' + '\n'.join(lines))
    return '\n\n'.join(parts)


def titled(version, title, frags):
    text = read(CHANGELOG)
    if re.search(r'^## ' + re.escape(version) + ' ', text, re.M):
        die(f'{CHANGELOG} already has a {version} section')
    heading = f'## {version} - {title}'
    # The line ending is left out of the match, so it survives the swap.
    m = re.search(r'^## Unreleased[ \t]*(?=\r?$)', text, re.M)
    if m:
        nxt = re.search(r'^## ', text[m.end():], re.M)
        start, end = m.start(), (m.end() + nxt.start() if nxt else len(text))
        body = text[m.end():end]
    else:
        nxt = re.search(r'^## ', text, re.M)
        start = end = nxt.start() if nxt else len(text)
        body = ''
    if not frags:
        if not body.strip():
            die(f'nothing to release: ## Unreleased in {CHANGELOG} is empty and {FRAGMENTS}/ has no entries')
        return text[:m.start()] + heading + text[m.end():]
    section = merged([body] + [read(f) for f in frags])
    if not section.strip():
        die(f'nothing to release: the {FRAGMENTS}/ files are empty')
    nl = '\r\n' if '\r\n' in text else '\n'
    return text[:start] + (heading + '\n\n' + section + '\n\n').replace('\n', nl) + text[end:]


def left_out():
    """Changed files the tests would see but the commit would not hold."""
    import tests
    owned = {CHANGELOG, *(p for p, _, _ in STAMPS)}
    unstaged = [p for p in git('diff', '--name-only').splitlines()
                if p not in owned and not p.startswith(('package/', FRAGMENTS + '/'))]
    untracked = [p for p in git('ls-files', '-o', '--exclude-standard').splitlines()
                 if not p.startswith(tests.NOT_INPUTS)]
    return unstaged + untracked


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('version', nargs='?', help='X.Y.Z, as you want it released')
    ap.add_argument('title', nargs='?', help='the release title, e.g. "Spectators see the race"')
    ap.add_argument('--check', action='store_true', help='only check that the stamps agree')
    ap.add_argument('-m', '--message', action='append', default=[],
                    help='commit message body (repeatable, one paragraph each)')
    ap.add_argument('--dry-run', action='store_true', help='say what would change, write nothing')
    ap.add_argument('--no-commit', action='store_true', help='make the changes, do not commit')
    ap.add_argument('--no-tests', action='store_true', help='skip the test suite')
    ap.add_argument('--allow-main', action='store_true', help='commit straight onto main')
    a = ap.parse_args()
    if a.check:
        print(check())
        return
    if a.version is None or a.title is None:
        ap.error('a release needs a version and a title')

    v, title = a.version.strip(), a.title.strip()
    if not re.fullmatch(r'\d+\.\d+\.\d+', v):
        die(f'"{v}" is not X.Y.Z')
    if not title or '\n' in title:
        die('the title must be one non-empty line')

    branch = git('branch', '--show-current')
    if branch == 'main' and not a.allow_main and not a.dry_run:
        die('on main: release on the PR branch, or pass --allow-main')
    if git('tag', '-l', 'v' + v) or git('ls-remote', '--tags', 'origin', 'refs/tags/v' + v, check=False):
        die(f'v{v} is already tagged')
    loose = left_out()
    if loose and not a.dry_run:
        die('these would be tested but not committed; git add them (they join the release commit) '
            'or stash them:\n  ' + '\n  '.join(loose))
    staged = [p for p in git('diff', '--cached', '--name-only').splitlines()]

    files, current = stamped(v)
    if current == {v}:
        die(f'the stamps already say {v}')
    if len(current) > 1:
        print(f'note: the stamps disagreed ({", ".join(sorted(current))}); all become {v}')
    was = max(current, key=vkey)
    if vkey(v) <= vkey(was):
        print(f'note: {v} is not above the current {was}')
    frags = fragments()
    log = titled(v, title, frags)

    print(f'release {was} -> {v} "{title}" on {branch or "a detached HEAD"}')
    if a.dry_run:
        for path in files:
            print('  would stamp ' + path)
        for f in frags:
            print('  would fold in and delete ' + f)
        if staged:
            print(f'  would commit {len(staged)} staged file(s) with it')
        for p in loose:
            print('  NOT staged, so it would refuse: ' + p)
        print(f'  would title {CHANGELOG}, rebuild package/, run the tests if needed and commit')
        return

    for path, text in files.items():
        write(path, text)
    write(CHANGELOG, log)

    r = subprocess.run([sys.executable, os.path.join('tools', 'deploy.py'), '--build-only'],
                       cwd=ROOT, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout + r.stderr)
        die('deploy.py --build-only failed; nothing committed (git restore . to undo)')

    if not a.no_tests:
        import tests
        if not tests.ensure():
            die('tests failed; nothing committed (git restore . to undo)')

    # Only now: an untracked fragment deleted before a failure is gone for good.
    for f in frags:
        os.remove(os.path.join(ROOT, f))
    if a.no_commit:
        print('changes made, not committed')
        return
    git('add', '--', CHANGELOG, 'package', *[p for p, _, _ in STAMPS])
    if git('ls-files', '--', FRAGMENTS):
        git('add', '-A', '--', FRAGMENTS)
    body = a.message or [f'All nine build stamps to {v}, the CHANGELOG section titled, package/ rebuilt.']
    git('commit', '-q', '-m', f'Release {v}: {title}', *[x for p in body for x in ('-m', p)])
    print(f'committed {git("rev-parse", "--short", "HEAD")}'
          + (f' with {len(staged)} staged file(s)' if staged else '')
          + f'. Push and merge the PR: the merge to main publishes v{v}.')


if __name__ == '__main__':
    main()
