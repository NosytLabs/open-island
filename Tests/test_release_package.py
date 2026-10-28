import subprocess
import shutil
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class ReleasePackage(unittest.TestCase):
    def test_package_contains_app_and_both_plugins(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = root / 'OpenIsland.app' / 'Contents' / 'MacOS'
            app.mkdir(parents=True)
            (app / 'OpenIsland').write_text('fixture executable')
            project = root / 'project'
            (project / 'scripts').mkdir(parents=True)
            shutil.copy(ROOT / 'scripts/package-release.sh', project / 'scripts/package-release.sh')
            for name in ('plugin', 'plugin-v2'):
                (project / name).mkdir()
                for filename in ('index.js', 'package.json'):
                    shutil.copy(ROOT / name / filename, project / name / filename)
                (project / name / '.env').write_text('private fixture')
            for filename in ('README.md', 'LICENSE'):
                shutil.copy(ROOT / filename, project / filename)
            archive = root / 'release.zip'
            result = subprocess.run(['bash', str(project / 'scripts/package-release.sh'),
                                     str(root / 'OpenIsland.app'), str(archive)],
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            with zipfile.ZipFile(archive) as package:
                names = set(package.namelist())
            self.assertTrue({'OpenIsland.app/Contents/MacOS/OpenIsland',
                             'plugin/index.js', 'plugin/package.json',
                             'plugin-v2/index.js', 'plugin-v2/package.json',
                             'README.md', 'LICENSE'} <= names)
            self.assertFalse(any(name.endswith('/.env') for name in names))


if __name__ == '__main__':
    unittest.main()
