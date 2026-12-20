#!/usr/bin/env python3
"""Require the affected service instructions and handoff in the net PR diff."""
import argparse
import json
import re
import subprocess
import sys


def git(*args):
    return subprocess.check_output(['git', *args])


def commit(ref):
    return git('rev-parse', '--verify', '--end-of-options', ref + '^{commit}').decode().strip()


def content(revision, path):
    """Read tracked Markdown from Git, without following symlinks or trusting the working tree."""
    entry = git('ls-tree', '-z', revision, '--', path)
    if not entry.startswith((b'100644 blob ', b'100755 blob ')):
        return ''
    text = git('cat-file', 'blob', f'{revision}:{path}').decode('utf-8')
    text = re.sub(r'<!--.*?-->', '', text, flags=re.DOTALL)
    return ''.join(text.split())


def check(base, head):
    base, head = commit(base), commit(head)
    start = git('merge-base', base, head).decode().strip()
    paths = git('diff', '--name-only', '--no-renames', '-z', start, head, '--')
    changed = {p.decode('utf-8', 'surrogateescape') for p in paths.split(b'\0') if p}

    # Read ownership from the target. A PR cannot exempt itself by editing the catalog.
    catalog = json.loads(git('cat-file', 'blob', f'{base}:skills/catalog.json'))
    skills = {item['id']: item['path'] for item in catalog['skills']}
    missing = []
    complete = False
    for service in catalog['services']:
        pair = (skills[service['skillId']], service['continuation'])
        roots = (*service['sourcePaths'], *service['contracts'], *pair)
        affected = any(path == root or path.startswith(root + '/') for path in changed for root in roots)
        gaps = []
        for path in pair:
            current = content(head, path) if path in changed else ''
            if not current or any(current == content(rev, path) for rev in {start, base}):
                gaps.append(path)
        if affected:
            missing.extend(gaps)
        if not gaps:
            complete = True

    if missing:
        return 'Update the affected service files in this PR: ' + ', '.join(missing)
    if not complete:
        return 'Update SKILL.md and continuation.md together for one affected service under skills/ in this PR.'
    return None


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('base', help='PR target revision')
    parser.add_argument('head', nargs='?', default='HEAD', help='PR head revision')
    args = parser.parse_args()
    if error := check(args.base, args.head):
        sys.exit(error)
    print('Service skill and continuation changes found. Review their accuracy with the PR.')
