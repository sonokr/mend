#!/usr/bin/env python3
"""Build a reproducible Spoon ZIP from an explicit file allowlist."""
import hashlib
import json
import re
import zipfile
from pathlib import Path

from check_public import ROOT, check


def package():
    if not check():
        raise SystemExit('Refusing to package a failing public source tree.')
    version = (ROOT / 'VERSION').read_text().strip()
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        raise SystemExit('Invalid VERSION.')
    source = ROOT / 'Mend.spoon'
    if not (source / 'init.lua').is_file():
        raise SystemExit('Mend.spoon/init.lua is missing.')
    source_text = (source / 'init.lua').read_text()
    if not re.search(r'version\s*=\s*[\'\"]' + re.escape(version) + r'[\'\"]', source_text):
        raise SystemExit('Spoon version does not match VERSION.')
    entries = [(str(p.relative_to(ROOT)), p.read_bytes())
               for p in sorted(source.rglob('*.lua'))]
    entries.append(('Mend.spoon/LICENSE', (ROOT / 'LICENSE').read_bytes()))
    output = ROOT / 'dist'
    output.mkdir(exist_ok=True)
    archive = output / 'Mend.spoon.zip'
    with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED) as zf:
        for name, data in sorted(entries):
            info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            zf.writestr(info, data)
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    (output / 'SHA256SUMS').write_text(f'{checksum}  {archive.name}\n')
    manifest = {'name': 'Mend', 'version': version, 'sha256': checksum,
                'archive': archive.name, 'files': sorted(name for name, _ in entries)}
    (output / 'Mend.manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'Built {archive.relative_to(ROOT)} ({archive.stat().st_size} bytes).')


if __name__ == '__main__':
    package()
