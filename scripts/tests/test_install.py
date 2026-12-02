import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest import mock

MODULE = Path(__file__).resolve().parents[1] / 'install.py'
SPEC = importlib.util.spec_from_file_location('mend_install', MODULE)
installer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(installer)


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.config = self.home / '.hammerspoon'
        self.source = self.home / 'source/Mend.spoon'
        self.source.mkdir(parents=True)
        (self.source / 'init.lua').write_text('return { name = "Mend" }\n')

    def test_prepare_does_not_create_files(self):
        installer.prepare(self.config, self.home)
        self.assertFalse(self.config.exists())

    def test_existing_configuration_is_preserved_and_backed_up(self):
        self.config.mkdir()
        original = '-- My other hotkeys\nhs.alert.show("Ready")\n'
        (self.config / 'init.lua').write_text(original)
        backup = installer.install(self.config, self.home, self.source)
        self.assertEqual((backup / 'init.lua').read_text(), original)
        self.assertTrue((self.config / 'init.lua').read_text().startswith(original))
        self.assertEqual((self.config / 'Spoons/Mend.spoon/init.lua').read_text(),
                         (self.source / 'init.lua').read_text())

    def test_reinstall_is_idempotent_and_preserves_manual_code(self):
        installer.install(self.config, self.home, self.source)
        init = self.config / 'init.lua'
        init.write_text(init.read_text() + '\n-- More settings\n')
        before = init.read_text()
        backup = installer.install(self.config, self.home, self.source)
        self.assertEqual(init.read_text(), before)
        self.assertTrue((backup / 'Mend.spoon/init.lua').exists())

    def test_manual_mend_configuration_not_duplicated(self):
        custom = 'hs.loadSpoon("Mend")\nspoon.Mend:configure({showClock=false}):start()\n'
        self.assertEqual(installer.configure_text(custom), custom)

    def assertAppended(self, text):
        result = installer.configure_text(text)
        self.assertTrue(result.startswith(text))
        self.assertEqual(result.count(installer.BEGIN), 1)

    def test_commented_mend_load_does_not_count(self):
        self.assertAppended('-- hs.loadSpoon("Mend")\n')
        self.assertAppended('  --hs.loadSpoon("Mend")\nhs.alert.show("x")\n')
        self.assertAppended('hs.alert.show("x") -- hs.loadSpoon("Mend")\n')
        self.assertAppended('--[[\nhs.loadSpoon("Mend")\n]]\n')
        self.assertAppended('--[==[ hs.loadSpoon("Mend")\nspoon.Mend:start()\n]==] print(1)\n')
        self.assertAppended('local s = [[ hs.loadSpoon("Mend") ]]\n')

    def test_active_custom_config_untouched_around_comments(self):
        for text in ['--[[ note ]] hs.loadSpoon("Mend")\nspoon.Mend:start()\n',
                     'local p = "a--b"\nhs.loadSpoon(\'Mend\') -- mine\n',
                     'hs.loadSpoon("Mend") --[[ x ]] spoon.Mend:start()\n']:
            self.assertEqual(installer.configure_text(text), text)

    def test_dashes_inside_string_do_not_hide_code(self):
        text = 'local p = "--[["\nhs.loadSpoon("Mend")\n'
        self.assertEqual(installer.configure_text(text), text)
        text = 'local p = "a -- b"\nhs.alert.show(p)\n'
        self.assertAppended(text)

    def test_unterminated_long_comment_is_refused(self):
        with self.assertRaisesRegex(ValueError, 'unterminated'):
            installer.configure_text('--[[ hs.loadSpoon("Mend")\n')

    def test_commented_legacy_helper_does_not_block(self):
        self.assertAppended('-- dofile(hs.configdir .. "/rectangle-margin.lua")\n')
        self.assertAppended('--[[ dofile("right-edge-guard.lua") ]]\n')

    def test_active_legacy_helper_with_comment_still_blocks(self):
        with self.assertRaisesRegex(ValueError, 'older personal'):
            installer.configure_text('dofile("rectangle-margin.lua") -- old\n')

    def test_only_lua_files_are_installed(self):
        (self.source / 'sub').mkdir()
        (self.source / 'sub/util.lua').write_text('return 1\n')
        (self.source / '.DS_Store').write_bytes(b'\0\1')
        (self.source / 'debug.log').write_text('log')
        (self.source / 'sub/blob.bin').write_bytes(b'\xff')
        (self.source / 'dir.lua').mkdir()
        installer.install(self.config, self.home, self.source)
        spoon = self.config / 'Spoons/Mend.spoon'
        self.assertEqual((spoon / 'sub/util.lua').read_text(), 'return 1\n')
        self.assertTrue((spoon / 'init.lua').is_file())
        for name in ('.DS_Store', 'debug.log', 'sub/blob.bin', 'dir.lua'):
            self.assertFalse((spoon / name).exists(), name)

    def test_init_write_failure_restores_old_spoon_and_init(self):
        old = self.config / 'Spoons/Mend.spoon'
        old.mkdir(parents=True)
        (old / 'init.lua').write_text('old spoon')
        (self.config / 'init.lua').write_text('-- original\n')
        with mock.patch.object(installer.os, 'replace', side_effect=OSError('boom')):
            with self.assertRaises(OSError):
                installer.install(self.config, self.home, self.source)
        self.assertEqual((old / 'init.lua').read_text(), 'old spoon')
        self.assertEqual((self.config / 'init.lua').read_text(), '-- original\n')
        self.assertEqual([p.name for p in (self.config / 'Spoons').iterdir()], ['Mend.spoon'])
        self.assertEqual([p.name for p in self.config.iterdir() if p.name.startswith('.mend-')], [])

    def test_legacy_helper_requires_migration(self):
        text = 'dofile(hs.configdir .. "/rectangle-margin.lua")\n'
        with self.assertRaisesRegex(ValueError, 'older personal'):
            installer.configure_text(text)

    def test_broken_markers_are_rejected(self):
        for text in [installer.BEGIN, installer.END,
                     installer.END + '\n' + installer.BEGIN,
                     installer.END + installer.BEGIN,
                     installer.BLOCK + '\n' + installer.BLOCK]:
            with self.assertRaises(ValueError):
                installer.configure_text(text)

    def test_symlink_init_is_not_replaced(self):
        self.config.mkdir()
        actual = self.home / 'real-init.lua'
        actual.write_text('-- original')
        (self.config / 'init.lua').symlink_to(actual)
        with self.assertRaisesRegex(ValueError, 'symbolic link'):
            installer.prepare(self.config, self.home)
        self.assertEqual(actual.read_text(), '-- original')

    def test_config_outside_home_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'inside your home'):
            installer.prepare(self.home.parent / 'outside', self.home)

    def test_ancestor_link_outside_home_is_rejected(self):
        self.config.symlink_to(self.home.parent, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'inside your home'):
            installer.prepare(self.config, self.home)

    def test_symlink_source_is_rejected(self):
        link = self.home / 'linked-source'
        link.symlink_to(self.source, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'symbolic link'):
            installer.install(self.config, self.home, link)
        self.assertFalse(self.config.exists())


if __name__ == '__main__':
    unittest.main()
