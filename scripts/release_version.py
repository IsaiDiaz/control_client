#!/usr/bin/env python3
"""Compute a develop release from reachable tags and commit messages."""
import re
import subprocess
import sys

TAG = re.compile(r"develop-v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
BREAKING = re.compile(r"^(?:[\w-]+(?:\([^\n)]*\))?!:|BREAKING[ -]CHANGE:)", re.MULTILINE)
FEATURE = re.compile(r"^feat(?:\([^\n)]*\))?!?:", re.MULTILINE)


def git(*args):
    return subprocess.check_output(['git', *args], text=True).strip()


def version(tags, messages):
    if not tags:
        return (0, 0, 1)
    major, minor, patch = max(tags)
    if BREAKING.search(messages):
        return major + 1, 0, 0
    if FEATURE.search(messages):
        return major, minor + 1, 0
    return major, minor, patch + 1


def main():
    sha = git('rev-parse', '--verify', sys.argv[1] + '^{commit}')
    tags = []
    for name in git('tag', '--merged', sha, '--list', 'develop-v*').splitlines():
        match = TAG.fullmatch(name)
        if match:
            tags.append((tuple(map(int, match.groups())), name, git('rev-list', '-n', '1', name)))
    same = [item for item in tags if item[2] == sha]
    if len(same) > 1:
        raise ValueError('multiple develop tags point to this commit')
    latest = max(tags, default=None)
    if same and latest != same[0]:
        raise ValueError('commit tag is not the latest reachable version')
    previous = max((item for item in tags if not same or item != same[0]), default=None)
    base = previous[1] if previous else None
    commits = git('log', '--format=%s%n%b', f'{base}..{sha}' if base else sha)
    result = same[0][0] if same else version([item[0] for item in tags], commits)
    number = int(git('rev-list', '--count', sha))
    if number < 1 or number > 2100000000:
        raise ValueError('Android versionCode out of range')
    print('.'.join(map(str, result)))
    print(number)
    print(base or '')


if __name__ == '__main__':
    main()
