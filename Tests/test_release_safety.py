"""Exercise release ordering without contacting GitHub or building an app."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ReleaseSafety(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='island-release-test-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / 'scripts').mkdir()
        (self.root / 'dist').mkdir()
        (self.root / 'bin').mkdir()
        shutil.copy2(ROOT / 'scripts/release.sh', self.root / 'scripts/release.sh')
        (self.root / 'VERSION').write_text('1.2.3\n')
        self.trace = self.root / 'trace'
        self.tool(self.root / 'scripts/build.sh', '[ ! -e dist/AppIcon.icns ] || exit 8; mkdir -p dist/OpenIsland.app; printf app > dist/OpenIsland.app/binary')
        self.tool(self.root / 'scripts/package-release.sh', 'printf zip > "$2"')
        self.tool(self.root / 'bin/git', '''
case "$1" in
  diff) exit 0;;
  rev-parse) printf 'fixture-sha\\n';;
  remote) printf 'https://github.com/NosytLabs/open-island.git\\n';;
  ls-remote) [ "${FIXTURE_FAIL:-}" != remote_unavailable ] || exit 1
    if [ "${FIXTURE_FAIL:-}" = preexisting ] || { [ "${FIXTURE_FAIL:-}" = raced_tag ] && [ -f "$FIXTURE_ROOT/tag-created" ]; }; then
      printf 'other-sha\\trefs/tags/v1.2.3\\n'
    elif [ -f "$FIXTURE_ROOT/tag-created" ]; then printf 'fixture-sha\\trefs/tags/v1.2.3\\n'; fi;;
  push) touch "$FIXTURE_ROOT/tag-created";;
esac
''')
        self.tool(self.root / 'bin/uname', 'printf "Darwin\\n"')
        self.tool(self.root / 'bin/swift', '''
case "$*" in
  *--show-bin-path*) mkdir -p "$FIXTURE_ROOT/build"; printf binary > "$FIXTURE_ROOT/build/OpenIsland"; printf '%s\\n' "$FIXTURE_ROOT/build";;
  *) exit 0;;
esac
''')
        self.tool(self.root / 'bin/codesign', 'exit 0')
        self.tool(self.root / 'bin/curl', '''
printf '%s\\n' curl >> "$FIXTURE_TRACE"
case "$*" in *uploads.github.com*) printf '{"message":"upload failed"}';; *) printf '{"id":1}';; esac
''')
        self.tool(self.root / 'bin/gh', '''
printf '%s\\n' "$*" >> "$FIXTURE_TRACE"
case "$2" in
  create) [ "${FIXTURE_FAIL:-}" != create ];;
  view) [ "${FIXTURE_FAIL:-}" != view ] && printf '{"isDraft":true,"assets":[{"name":"OpenIsland-1.2.3-macos.zip"}]}' ;;
  download) [ "${FIXTURE_FAIL:-}" != download ] || exit 1
    while [ "$#" -gt 0 ]; do if [ "$1" = --dir ]; then shift; if [ "${FIXTURE_FAIL:-}" = mismatch ]; then printf other; else printf zip; fi > "$1/OpenIsland-1.2.3-macos.zip"; break; fi; shift; done;;
  edit) [ "${FIXTURE_FAIL:-}" != publish ];;
esac
''')
        self.env = {**os.environ, 'PATH': f'{self.root / "bin"}:/usr/bin:/bin',
                    'FIXTURE_TRACE': str(self.trace), 'FIXTURE_ROOT': str(self.root),
                    'OPENISLAND_GH_TOKEN': 'fixture'}

    def tool(self, path, body):
        path.write_text('#!/bin/bash\nset -eu\n' + body + '\n')
        path.chmod(0o755)

    def run_release(self, failure=''):
        return subprocess.run(['bash', str(self.root / 'scripts/release.sh'), '--publish'],
            cwd=self.root, env={**self.env, 'FIXTURE_FAIL': failure},
            text=True, capture_output=True, timeout=10)

    def test_failed_upload_never_publishes(self):
        result = self.run_release('create')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('release edit', self.trace.read_text())

    def test_existing_tag_never_creates_a_release(self):
        result = self.run_release('preexisting')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.trace.exists())

    def test_unavailable_remote_never_creates_a_tag(self):
        result = self.run_release('remote_unavailable')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / 'tag-created').exists())

    def test_stale_generated_icon_is_not_included(self):
        (self.root / 'dist/AppIcon.icns').write_text('stale icon')
        result = self.run_release()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_tag_mismatch_after_push_never_creates_a_release(self):
        result = self.run_release('raced_tag')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.trace.exists())

    def test_failed_download_never_publishes(self):
        result = self.run_release('download')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('release edit', self.trace.read_text())

    def test_mismatched_download_never_publishes(self):
        result = self.run_release('mismatch')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('release edit', self.trace.read_text())

    def test_publishes_only_after_draft_asset_download_matches(self):
        result = self.run_release()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        calls = self.trace.read_text().splitlines()
        self.assertIn('--draft', calls[0])
        self.assertLess(next(i for i, call in enumerate(calls) if 'release download' in call),
                        next(i for i, call in enumerate(calls) if 'release edit' in call))


if __name__ == '__main__':
    unittest.main()
