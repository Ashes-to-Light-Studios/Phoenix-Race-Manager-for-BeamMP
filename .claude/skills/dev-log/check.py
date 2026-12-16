#!/usr/bin/env python3
"""Check a dev-log against the rules in SKILL.md.

    python .claude/skills/dev-log/check.py "Claude outputs/devlog-2026-12-15.md"

Prints the length and every problem. Exit code 1 if there is one.
"""

import re
import sys

LIMIT = 2000   # one Discord message

RULES = [
    (r'[\N{EN DASH}\N{EM DASH}]', 'a dash: use a comma, colon or hyphen'),
    (r'[\U00002190-\U00002BFF\U0000FE0F\U0001F000-\U0001FAFF]', 'an emoji or symbol'),
    (r'\*\*|__|`', 'bold or code formatting'),
    (r'^\s*(#|[-*] |\d+\. |> )', 'a markdown heading, list or quote'),
    (r'https?://|\]\(', 'a link'),
]


def problems(text):
    out = []
    # Discord counts UTF-16 units.
    size = len(text.encode('utf-16-le')) // 2
    if size > LIMIT:
        out.append(f'{size - LIMIT} characters over the {LIMIT} limit')
    lines = text.split('\n')
    if not re.fullmatch(r'Phoenix Race Manager \d+\.\d+\.\d+: dev log', lines[0]):
        out.append('line 1: not "Phoenix Race Manager X.Y.Z: dev log"')
    for n, line in enumerate(lines, 1):
        for rx, what in RULES:
            if re.search(rx, line):
                out.append(f'line {n}: {what}: {line[:60]}')
    return size, out


def main():
    # A Windows console cannot print an emoji, and the report quotes them.
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    with open(sys.argv[1], encoding='utf-8-sig') as f:
        size, out = problems(f.read().strip())
    print(f'{size} of {LIMIT} characters')
    for p in out:
        print('FAIL ' + p)
    if out:
        sys.exit(1)
    print('ok')


if __name__ == '__main__':
    main()
