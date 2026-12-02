#!/usr/bin/env python3
"""Preview or install Mend without replacing an existing Hammerspoon config."""
import argparse
import os
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BEGIN = '-- >>> Mend (managed by mend/scripts/install.py) >>>'
END = '-- <<< Mend (managed by mend/scripts/install.py) <<<'
BLOCK = BEGIN + '\nhs.loadSpoon("Mend")\nspoon.Mend:start()\n' + END
DEPENDENCIES = [('hammerspoon', 'Hammerspoon.app', 'org.hammerspoon.Hammerspoon'),
                ('rectangle', 'Rectangle.app', 'com.knollsoft.Rectangle')]


def checked_path(path, home):
    path = Path(path).expanduser().absolute()
    if not path.resolve().is_relative_to(home.resolve()):
        raise ValueError('The Hammerspoon directory must resolve inside your home directory.')
    return path


def lua_code(text):
    """Return text with Lua comments removed and long strings blanked.

    Quoted strings are kept so their contents can still be matched. Unterminated
    long comments or strings are refused rather than guessed at.
    """
    out, i, n = [], 0, len(text)
    while i < n:
        if text.startswith('--', i):
            long_open = re.match(r'\[(=*)\[', text[i + 2:])
            if long_open:
                close = ']' + long_open.group(1) + ']'
                end = text.find(close, i + 2 + long_open.end())
                if end < 0:
                    raise ValueError('init.lua has an unterminated Lua long comment; leaving it untouched.')
                i = end + len(close)
                out.append(' ')
            else:
                end = text.find('\n', i)
                i = n if end < 0 else end  # Keep the newline.
            continue
        char = text[i]
        if char in '"\'':
            j = i + 1
            while j < n and text[j] != char and text[j] != '\n':
                j += 2 if text[j] == '\\' else 1
            out.append(text[i:j + 1])
            i = j + 1
            continue
        long_open = re.match(r'\[(=*)\[', text[i:]) if char == '[' else None
        if long_open:
            close = ']' + long_open.group(1) + ']'
            end = text.find(close, i + long_open.end())
            if end < 0:
                raise ValueError('init.lua has an unterminated Lua long string; leaving it untouched.')
            i = end + len(close)
            out.append('""')
            continue
        out.append(char)
        i += 1
    return ''.join(out)


def configure_text(text):
    code = lua_code(text)
    if re.search(r'dofile\s*\([^)]*(?:rectangle-margin|right-edge-guard)\.lua', code):
        raise ValueError('An older personal Mend helper is loaded. Follow the migration guide first.')
    if text.count(BEGIN) != text.count(END) or text.count(BEGIN) > 1:
        raise ValueError('The existing Mend configuration block is malformed; leaving it untouched.')
    if BEGIN in text:
        start, end_marker = text.index(BEGIN), text.index(END)
        if end_marker < start:
            raise ValueError('The Mend configuration markers are out of order.')
        end = end_marker + len(END)
        return text[:start] + BLOCK + text[end:]
    if re.search(r'hs\.loadSpoon\s*\(\s*["\']Mend["\']', code):
        return text  # A manually configured Mend block remains under its owner's control.
    return text + ('\n\n' if text and not text.endswith('\n') else '\n' if text else '') + BLOCK + '\n'


def prepare(config_dir, home):
    config_dir = checked_path(config_dir, home)
    init = config_dir / 'init.lua'
    spoon = config_dir / 'Spoons/Mend.spoon'
    for path in (init, config_dir / 'Spoons', spoon):
        checked_path(path, home)
        if path.is_symlink():
            raise ValueError(f'Refusing to replace a symbolic link: {path}. Use the manual installation.')
    if init.exists() and not init.is_file():
        raise ValueError('init.lua exists but is not a regular file.')
    if spoon.exists() and not spoon.is_dir():
        raise ValueError('Mend.spoon exists but is not a directory.')
    original = init.read_text() if init.exists() else ''
    return config_dir, init, spoon, configure_text(original)


def install(config_dir, home, source=ROOT / 'Mend.spoon'):
    config_dir, init, spoon, text = prepare(config_dir, home)
    if not (source / 'init.lua').is_file():
        raise ValueError('The source Mend.spoon is missing init.lua.')
    if source.is_symlink() or any(p.is_symlink() for p in source.rglob('*')):
        raise ValueError('The source Spoon contains a symbolic link.')
    config_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    spoon.parent.mkdir(exist_ok=True)
    backup_root = checked_path(home / '.local/state/mend/install-backups', home)
    backup_root.mkdir(parents=True, exist_ok=True, mode=0o700)
    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ-')
    backup = Path(tempfile.mkdtemp(prefix=stamp, dir=backup_root))
    if init.exists():
        shutil.copy2(init, backup / 'init.lua')
        (backup / 'init.lua').chmod(0o600)
    init_mode = stat.S_IMODE(init.stat().st_mode) if init.exists() else 0o600
    with tempfile.TemporaryDirectory(prefix='.mend-install-', dir=spoon.parent) as staging:
        stage = Path(staging) / 'Mend.spoon'
        stage.mkdir()
        for path in sorted(source.rglob('*.lua')):  # Mirror the ZIP: regular Lua files only.
            if path.is_file() and not path.is_symlink():
                target = stage / path.relative_to(source)
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path, target)
        if (ROOT / 'LICENSE').exists():
            shutil.copy2(ROOT / 'LICENSE', stage / 'LICENSE')
        init_fd, init_temp_name = tempfile.mkstemp(prefix='.mend-init-', dir=config_dir)
        init_temp = Path(init_temp_name)
        try:
            with os.fdopen(init_fd, 'w') as handle:
                handle.write(text)
            init_temp.chmod(init_mode)
            had_spoon = spoon.exists()
            if had_spoon:
                spoon.rename(backup / 'Mend.spoon')
            try:
                stage.rename(spoon)
                os.replace(init_temp, init)
            except Exception:
                if spoon.exists():
                    shutil.rmtree(spoon)  # Only the new, staged Spoon.
                if had_spoon and (backup / 'Mend.spoon').exists():
                    (backup / 'Mend.spoon').rename(spoon)
                raise
        finally:
            init_temp.unlink(missing_ok=True)
    return backup


def active_config(home):
    result = subprocess.run(['/usr/bin/defaults', 'read', 'org.hammerspoon.Hammerspoon', 'MJConfigFile'],
                            capture_output=True, text=True)
    if result.returncode == 0 and result.stdout.strip():
        return checked_path(Path(result.stdout.strip()).expanduser().parent, home)
    return home / '.hammerspoon'


def app_installed(home, name, bundle_id):
    for base in (Path('/Applications'), home / 'Applications'):
        info = base / name / 'Contents/Info.plist'
        if info.is_file():
            try:
                if plistlib.loads(info.read_bytes()).get('CFBundleIdentifier') == bundle_id:
                    return True
            except (OSError, plistlib.InvalidFileException):
                pass
    return False


def find_brew():
    candidates = [Path('/opt/homebrew/bin/brew'), Path('/usr/local/bin/brew')]
    return next((str(path) for path in candidates if path.is_file()), shutil.which('brew'))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true', help='Install dependencies and add the managed Mend block.')
    parser.add_argument('--skip-deps', action='store_true', help='Only install the Spoon and config block.')
    parser.add_argument('--config-dir', type=Path, help='Hammerspoon config directory (auto-detected by default).')
    args = parser.parse_args()
    if sys.platform != 'darwin':
        parser.error('This installer is for macOS. The unit tests work on other platforms.')
    home = Path.home()
    try:
        config = args.config_dir or active_config(home)
        _, init, spoon, _ = prepare(config, home)  # Validate before installing dependencies.
        missing = [cask for cask, name, bundle in DEPENDENCIES if not app_installed(home, name, bundle)]
        print('Mend setup — ' + ('APPLY' if args.apply else 'PREVIEW (no changes)'))
        print(f'Hammerspoon configuration: {init}')
        print(f'Spoon: {spoon}')
        print('Dependency installs: ' + (', '.join(missing) if missing and not args.skip_deps else 'none'))
        print('Your existing init.lua is preserved; only the Mend block is added/updated.')
        if not args.apply:
            print('Run again with --apply to perform this setup.')
            return 0
        if missing and not args.skip_deps:
            brew = find_brew()
            if not brew:
                raise ValueError('Install Homebrew from https://brew.sh/ first, or install both apps manually and use --skip-deps.')
            env = {**os.environ, 'HOMEBREW_NO_AUTO_UPDATE': '1', 'HOMEBREW_NO_INSTALL_CLEANUP': '1'}
            subprocess.run([brew, 'install', '--cask', *missing], check=True, env=env)
        backup = install(config, home)
        print(f'Installed. Previous files are backed up in: {backup}')
        print('Next: open Hammerspoon or choose Reload Config, then select your display in Mend.')
        print('Complete the normal Accessibility prompts in Hammerspoon and Rectangle yourself.')
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f'Setup stopped: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
