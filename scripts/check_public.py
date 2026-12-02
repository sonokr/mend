#!/usr/bin/env python3
"""Check only the explicitly distributable source tree, without reading secrets."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FILES = ('README.md', 'LICENSE', 'SECURITY.md', '.gitignore', 'VERSION', 'Brewfile', 'VERIFICATION.md')
DIRECTORIES = ('Mend.spoon', 'tests', 'scripts', 'docs', 'examples', '.github')
PATTERNS = {
    'private home path': re.compile('/' + 'Users' + r'/[^\s/]+/'),
    'literal display UUID': re.compile(r'\b[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\b'),
    'private key': re.compile(r'-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----'),
    'GitHub token': re.compile(r'gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}'),
    'API token': re.compile(r'sk-(?:proj|ant)-[A-Za-z0-9_-]{20,}'),
}
FORBIDDEN = {'.DS_Store', '.env', 'settings.json', 'hs.settings.json'}


def public_files():
    result = [ROOT / p for p in FILES if (ROOT / p).is_file()]
    for dirname in DIRECTORIES:
        directory = ROOT / dirname
        if directory.exists():
            result.extend(p for p in directory.rglob('*')
                          if (p.is_file() or p.is_symlink()) and '__pycache__' not in p.parts
                          and p.suffix not in {'.pyc', '.luac'})
    return sorted(result)


def check():
    failures = []
    files = public_files()
    for path in files:
        label = str(path.relative_to(ROOT))
        if path.is_symlink() or not path.resolve().is_relative_to(ROOT):
            failures.append((label, 'symbolic link in distributable source'))
            continue
        if path.name in FORBIDDEN or path.name.startswith('.env.'):
            failures.append((label, 'private configuration file'))
            continue
        try:
            text = path.read_text(encoding='utf-8')
        except UnicodeDecodeError:
            # No images or binary payloads belong in the current public bundle.
            failures.append((label, 'unexpected binary file'))
            continue
        for name, pattern in PATTERNS.items():
            if pattern.search(text):
                failures.append((label, name))
    for filename, reason in failures:
        print(f'FAIL {filename}: {reason}', file=sys.stderr)
    if failures:
        return False
    print(f'Public-source check passed ({len(files)} files).')
    return True


if __name__ == '__main__':
    raise SystemExit(0 if check() else 1)
