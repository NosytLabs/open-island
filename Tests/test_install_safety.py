"""Run the real Bash installer with an isolated home and simulated macOS tools.

These Linux fixtures verify ordering, not a signed or native macOS installation.
"""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class InstallerSafety(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='openisland-installer-test-')
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.project = self.root / 'project'
        (self.project / 'scripts').mkdir(parents=True)
        shutil.copy2(ROOT / 'scripts/install.sh', self.project / 'scripts/install.sh')
        shutil.copy2(ROOT / 'scripts/uninstall.sh', self.project / 'scripts/uninstall.sh')
        (self.project / 'VERSION').write_text('0.0.0-fixture\n')
        (self.project / 'plugin').mkdir()
        (self.project / 'plugin/index.js').write_text('// new fixture plugin\n')
        (self.project / 'plugin/package.json').write_text('{"type":"module"}\n')
        (self.project / 'plugin-v2').mkdir()
        (self.project / 'plugin-v2/index.js').write_text('// v2 fixture plugin\n')
        (self.project / 'plugin-v2/package.json').write_text('{"type":"module"}\n')
        self.home = self.root / 'home'
        self.install = self.home / 'Applications'
        self.app = self.install / 'OpenIsland.app'
        (self.app / 'Contents/MacOS').mkdir(parents=True)
        self.binary = self.app / 'Contents/MacOS/OpenIsland'
        self.binary.write_text('previous working installation\n')
        self.binary.chmod(0o755)
        self.state = self.home / '.config/openisland'
        self.state.mkdir(parents=True)
        (self.state / 'app.pid').write_text('2147483647\n')
        (self.state / 'state.json').write_text('{"fixture":"retained"}\n')
        self.plugin = self.home / '.config/opencode/plugins/open-island'
        self.plugin.mkdir(parents=True)
        (self.plugin / 'index.js').write_text('// previous plugin\n')
        self.config = self.home / '.config/opencode/opencode.json'
        self.config.write_text('{"plugin":[]}\n')
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.trace = self.root / 'trace'
        installer = self.project / 'scripts/install.sh'
        installer.write_text(installer.read_text().replace(
            '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister',
            str(self.bin / 'lsregister')))
        self.tool('lsregister', 'echo lsregister >> "$FIXTURE_TRACE"')
        uninstaller = self.project / 'scripts/uninstall.sh'
        uninstaller.write_text(uninstaller.read_text().replace(
            '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister',
            str(self.bin / 'lsregister')))
        self.tool('uname', 'printf "%s\\n" "${FIXTURE_PLATFORM:-Darwin}"')
        self.tool('opencode', 'echo "${FIXTURE_OPENCODE_VERSION:-1.17.0}"')
        self.tool('swift', '''
case "$*" in
  *--version*) echo 'Swift fixture';;
  *--show-bin-path*)
    echo 'bin-path' >> "$FIXTURE_TRACE"
    [ "$FIXTURE_MODE" != 'path-failure' ] || exit 9
    printf '%s\\n' "$FIXTURE_BUILD_BIN";;
  *)
    echo 'build' >> "$FIXTURE_TRACE"
    [ "$FIXTURE_MODE" != 'build-failure' ] || exit 23
    mkdir -p "$FIXTURE_BUILD_BIN"
    if [ "$FIXTURE_MODE" != 'missing-binary' ]; then
      printf 'verified replacement fixture\\n' > "$FIXTURE_BUILD_BIN/OpenIsland"
    fi;;
esac
''')
        for name in ['pgrep', 'lsof']:
            self.tool(name, f'echo {name} >> "$FIXTURE_TRACE"; exit 1')
        self.tool('lsof', '''
echo lsof >> "$FIXTURE_TRACE"
[ "${FIXTURE_IN_USE:-0}" = 1 ] && exit 0
exit 1
''')
        self.tool('codesign', 'echo codesign >> "$FIXTURE_TRACE"')
        # Even on an unexpected host layout the fixture cannot remove an app
        # outside its own temporary tree. Native macOS execution is skipped.
        self.tool('rm', '''
echo "remove $*" >> "$FIXTURE_TRACE"
for value in "$@"; do
  case "$value" in -*) ;; "$FIXTURE_ROOT"/*) ;; *) echo 'refused external removal' >&2; exit 87;; esac
done
exec /bin/rm "$@"
''')
        self.environment = {
            **os.environ, 'HOME': str(self.home), 'PATH': f'{self.bin}:/usr/bin:/bin',
            'OPENISLAND_INSTALL_DIR': str(self.install), 'ISLAND_STATE_DIR': str(self.state),
            'FIXTURE_ROOT': str(self.root), 'FIXTURE_TRACE': str(self.trace),
            'FIXTURE_BUILD_BIN': str(self.project / '.build/fixture-bin'),
        }

    def tool(self, name, body):
        path = self.bin / name
        path.write_text('#!/bin/bash\nset -eu\n' + body + '\n')
        path.chmod(0o755)

    def snapshot(self):
        return {str(path.relative_to(self.home)): path.read_bytes()
                for path in self.home.rglob('*') if path.is_file()}

    def invoke(self, mode, **environment):
        return subprocess.run(['bash', str(self.project / 'scripts/install.sh')],
                              env={**self.environment, 'FIXTURE_MODE': mode, **environment},
                              capture_output=True, text=True, timeout=10)

    def assert_preserved_after_failure(self, mode):
        before = self.snapshot()
        result = self.invoke(mode)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.snapshot(), before, 'failed build must preserve app, plugin, PID and configuration')
        operations = self.trace.read_text() if self.trace.exists() else ''
        self.assertNotIn('pgrep', operations)
        self.assertNotIn('remove ', operations)

    def test_failed_compile_preserves_installed_application(self):
        self.assert_preserved_after_failure('build-failure')

    def test_failed_binary_path_query_preserves_installed_application(self):
        self.assert_preserved_after_failure('path-failure')

    def test_missing_compiled_binary_preserves_installed_application(self):
        self.assert_preserved_after_failure('missing-binary')

    def test_success_still_installs_app_and_plugin_after_verification(self):
        result = self.invoke('success')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.binary.read_text(), 'verified replacement fixture\n')
        self.assertEqual((self.plugin / 'index.js').read_text(), '// new fixture plugin\n')
        self.assertTrue((self.app / 'Contents/Info.plist').is_file())
        operations = self.trace.read_text().splitlines()
        self.assertLess(operations.index('build'), operations.index('lsof'))
        self.assertLess(operations.index('bin-path'), operations.index('lsof'))
        self.assertEqual((self.state / 'state.json').read_text(), '{"fixture":"retained"}\n')

    def test_unsupported_platform_makes_no_installation_changes(self):
        before = self.snapshot()
        result = self.invoke('success', FIXTURE_PLATFORM='Linux')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.snapshot(), before)
        self.assertFalse(self.trace.exists())

    def test_custom_install_does_not_kill_unrelated_pid_or_remove_other_app(self):
        custom = self.root / 'custom-applications'
        process = subprocess.Popen(['/bin/sleep', '30'])
        try:
            (self.state / 'app.pid').write_text(f'{process.pid}\n')
            result = self.invoke('success', OPENISLAND_INSTALL_DIR=str(custom))
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIsNone(process.poll(), 'unrelated process was killed')
            self.assertEqual(self.binary.read_text(), 'previous working installation\n')
            self.assertTrue((custom / 'OpenIsland.app/Contents/MacOS/OpenIsland').is_file())
            self.assertNotIn('lsregister', self.trace.read_text())
        finally:
            if process.poll() is None:
                process.terminate()
            process.wait()

    def test_in_use_target_is_preserved(self):
        before = self.snapshot()
        result = self.invoke('success', FIXTURE_IN_USE='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.snapshot(), before)

    def test_uninstall_preserves_other_app_and_unrelated_process(self):
        custom = self.root / 'custom-applications'
        custom_app = custom / 'OpenIsland.app/Contents/MacOS'
        custom_app.mkdir(parents=True)
        (custom_app / 'OpenIsland').write_text('custom app')
        process = subprocess.Popen(['/bin/sleep', '30'])
        try:
            (self.state / 'app.pid').write_text(f'{process.pid}\n')
            result = subprocess.run(['bash', str(self.project / 'scripts/uninstall.sh')],
                env={**self.environment, 'OPENISLAND_INSTALL_DIR': str(custom)},
                capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIsNone(process.poll(), 'unrelated process was killed')
            self.assertTrue(self.binary.exists())
            self.assertFalse((custom / 'OpenIsland.app').exists())
            self.assertTrue((self.plugin / 'index.js').exists())
        finally:
            if process.poll() is None:
                process.terminate()
            process.wait()

    def test_uninstall_refuses_to_remove_an_in_use_app(self):
        before = self.snapshot()
        result = subprocess.run(['bash', str(self.project / 'scripts/uninstall.sh')],
            env={**self.environment, 'FIXTURE_IN_USE': '1'},
            capture_output=True, text=True, timeout=10)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.snapshot(), before)

    def test_uninstall_can_remove_plugin_when_requested(self):
        self.config.unlink()
        result = subprocess.run(['bash', str(self.project / 'scripts/uninstall.sh')],
            env={**self.environment, 'OPENISLAND_REMOVE_PLUGIN': '1'},
            capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(self.plugin.exists())
        self.assertTrue((self.state / 'state.json').exists())

    def test_opencode_v2_installs_and_registers_directory(self):
        import json
        jq = shutil.which('jq')
        if not jq:
            self.skipTest('jq required')
        result = self.invoke('success', FIXTURE_OPENCODE_VERSION='2.2.0',
            PATH=f'{self.bin}:{Path(jq).parent}:/usr/bin:/bin')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.plugin / 'index.js').read_text(), '// v2 fixture plugin\n')
        config = json.loads(self.config.read_text())
        self.assertIn(str(self.plugin), config['plugins'])
        self.assertNotIn(str(self.plugin / 'index.js'), config.get('plugin', []))

    def test_uninstall_removes_v2_registration(self):
        import json
        jq = shutil.which('jq')
        if not jq:
            self.skipTest('jq required')
        self.config.write_text(json.dumps({'plugins':[str(self.plugin), 'keep-me']}))
        result = subprocess.run(['bash', str(self.project / 'scripts/uninstall.sh')],
            env={**self.environment, 'OPENISLAND_REMOVE_PLUGIN':'1',
                 'PATH':f'{self.bin}:{Path(jq).parent}:/usr/bin:/bin'},
            capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(json.loads(self.config.read_text())['plugins'], ['keep-me'])

    def test_custom_xdg_directory_is_used_for_v2_install_and_removal(self):
        import json
        jq = shutil.which('jq')
        if not jq:
            self.skipTest('jq required')
        xdg = self.root / 'custom-config'
        config = xdg / 'opencode/opencode.json'
        config.parent.mkdir(parents=True)
        config.write_text('{}')
        env = {'XDG_CONFIG_HOME':str(xdg), 'FIXTURE_OPENCODE_VERSION':'2.2.0',
               'PATH':f'{self.bin}:{Path(jq).parent}:/usr/bin:/bin'}
        result = self.invoke('success', **env)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        plugin = xdg / 'opencode/plugins/open-island'
        self.assertEqual((plugin / 'index.js').read_text(), '// v2 fixture plugin\n')
        self.assertEqual(json.loads(config.read_text())['plugins'], [str(plugin)])
        result = subprocess.run(['bash', str(self.project / 'scripts/uninstall.sh')],
            env={**self.environment, **env, 'OPENISLAND_REMOVE_PLUGIN':'1'},
            capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(plugin.exists())
        self.assertEqual(json.loads(config.read_text())['plugins'], [])
        self.assertEqual((self.plugin / 'index.js').read_text(), '// previous plugin\n')


if __name__ == '__main__':
    unittest.main()
