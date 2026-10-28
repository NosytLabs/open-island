# OpenIsland

OpenIsland is a macOS menu-bar and notch indicator intended to show OpenCode
activity. It consists of a Swift app and an OpenCode plugin that exchange state
through local files in `~/.config/openisland`.

**Integration status:** Permission delivery has not been verified end to end.
The plugin targets the older OpenCode API and does not load in OpenCode 2. The
installer also writes the older `plugin` configuration format; OpenCode 2 uses
`plugins` and directory paths. Do not rely on the permission buttons until the
integration has been verified with your version.

This repository is private. Source and release downloads require access. The
app uses an ad-hoc signature; it is not notarized with an Apple Developer ID.

## Requirements

- macOS 14 or later and Xcode Command Line Tools with Swift 6.
- OpenCode; version compatibility needs verification.
- Node.js 18 or later for the plugin tests, and optionally `jq` for registering
  the plugin in an existing OpenCode JSON configuration.

## Install from source

```sh
git clone https://github.com/NosytLabs/open-island.git
cd open-island
./scripts/install.sh
```

The installer builds the app, installs it in `~/Applications`, and copies the
plugin to `~/.config/opencode/plugins/open-island/`. If
`~/.config/opencode/opencode.json` exists and `jq` is available, the installer
adds an absolute file path to its `plugin` array. That registration targets the
older OpenCode configuration format and does not work with OpenCode 2.
Restart OpenCode after changing its configuration.

The installer replaces only the app at the selected location; quit that copy
before updating. A failed build leaves the existing app and configuration
intact. Later copy, signing or configuration failures are not rolled back.
Set `OPENISLAND_INSTALL_DIR` to choose a different app directory.

Launch with `open ~/Applications/OpenIsland.app`. The menu-bar menu includes
test indicators, permission actions, and Quit. The app exits after 60 seconds
of inactivity by default.

## Release download

The [latest published release](https://github.com/NosytLabs/open-island/releases)
is v1.1.2, older than the source tree. Its ZIP contains the app only; the plugin
must be obtained separately from the corresponding source. macOS may block the
ad-hoc signed app on first launch; use Finder's Open action only if you trust
the download.

## Usage and configuration

The indicator can show activity, history, todo progress, and permission
controls. Keyboard shortcuts are handled when OpenIsland receives keyboard
events; they are not registered as system-wide hotkeys.

Optional settings live in `~/.config/openisland/config.json`. Missing fields
use defaults:

```json
{
  "pollIntervalMs": 500,
  "autoQuitSeconds": 60,
  "launchGraceSeconds": 5,
  "expandedCardWidth": 340,
  "showPermissionButtons": true,
  "soundOnPermission": true,
  "sounds": { "enabled": true }
}
```

State and permission replies are stored locally in the same directory. Tool
labels can include commands or file paths; treat those files as private.

## Development

```sh
swift build -c release
./scripts/test.sh
python3 -m unittest discover -s Tests -p 'test_install_safety.py' -v
./scripts/build.sh --sign
```

Installer fixtures simulate system tools; they do not replace native installation
or a live OpenCode permission test. `scripts/build.sh` creates
`dist/OpenIsland.app`; add `--icons` to attempt icon generation.

To remove the selected app, quit it and run `./scripts/uninstall.sh`. State and
the shared plugin are preserved by default. To remove the plugin as well, run
`OPENISLAND_REMOVE_PLUGIN=1 ./scripts/uninstall.sh`; `jq` is needed to remove
its entry from an existing OpenCode configuration.

## License

[MIT](LICENSE).
