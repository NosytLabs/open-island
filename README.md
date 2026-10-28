# OpenIsland

OpenIsland is a macOS menu-bar and notch indicator intended to show OpenCode
activity. It consists of a Swift app and an OpenCode plugin that exchange state
through local files in `~/.config/openisland` (or `$XDG_CONFIG_HOME/openisland`
when `XDG_CONFIG_HOME` is set).

**Integration status:** The OpenCode 2 adapter is under active testing. Review
the request details in the card before choosing Allow once or Deny. If the
session's project cannot be resolved, respond in OpenCode instead. A complete,
provider-backed file-reading session has been tested with OpenCode 1.19.5 and
2.2.0. OpenCode 1 permission responses are not available in the app because
their full context is not verified; respond in OpenCode.

The app uses an ad-hoc signature; it is not notarized with an Apple Developer ID.

## Requirements

- macOS 14 or later and Xcode Command Line Tools with Swift 6.
- OpenCode 1.19.5 or 2.2.0 were tested; other versions may differ.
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
registers a directory in `plugins` for OpenCode 2, or a file in `plugin` for
OpenCode 1. If OpenCode is absent, the installer selects the older plugin; run
the installer again after installing OpenCode. JSONC configuration requires
manual setup.
Restart OpenCode after changing its configuration.

The installer replaces only the app at the selected location; quit that copy
before updating. A failed build leaves the existing app and configuration
intact. Later copy, signing or configuration failures are not rolled back.
Set `OPENISLAND_INSTALL_DIR` to choose a different app directory.

Launch with `open ~/Applications/OpenIsland.app`. The menu-bar menu includes
test indicators and Quit. The app exits after 60 seconds
of inactivity by default.

## Release download

Get a ZIP from [Releases](https://github.com/NosytLabs/open-island/releases).
Version 1.1.2 and earlier contain only the app; obtain the matching plugin from
the corresponding source. Newer archives include the app and both plugin
versions. The v1.1.3 macOS ZIP is built for Apple silicon; Intel Mac users can
build from source. To install a newer archive:

1. Unzip it and move `OpenIsland.app` to `~/Applications`.
2. Copy the contents of `plugin-v2/` (for OpenCode 2) or `plugin/` (for
   OpenCode 1) to `~/.config/opencode/plugins/open-island/`.
3. For OpenCode 2, add the absolute **directory** path to the `plugins` array
   in your OpenCode configuration. For OpenCode 1, add the absolute `index.js`
   path to the `plugin` array. Preserve existing entries and restart OpenCode.
4. Open the app and test your integration. macOS may block the ad-hoc signed
   app on first launch; use Finder's Open action only if you trust the download.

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

State and permission replies are stored locally in the same directory. Request
details can include commands, file paths, and other sensitive data. The default
state directory and its files are restricted to the current user. If you set
`ISLAND_STATE_DIR`, create a private directory accessible only to your user.
Existing filesystem ACLs are not checked; ensure they do not grant other users
access to the directory.

## Development

```sh
swift build -c release
./scripts/test.sh
python3 -m unittest discover -s Tests -p 'test_install_safety.py' -v
python3 -m unittest discover -s Tests -p 'test_release_package.py' -v
python3 -m unittest discover -s Tests -p 'test_release_safety.py' -v
./scripts/build.sh --sign
```

Installer fixtures simulate system tools; they do not replace native installation
or a live OpenCode permission test. `scripts/build.sh` creates
`dist/OpenIsland.app`; add `--icons` to attempt icon generation.
With a clean committed checkout and authenticated GitHub CLI,
`./scripts/release.sh` creates a new tag and a draft release, then checks the uploaded ZIP;
`./scripts/release.sh --publish` publishes only after that check succeeds.
If the release fails after the tag or draft is created, inspect those before
trying again; the script does not replace existing tags or releases.

The OpenCode 2 adapter currently displays session and tool activity and queues
permission requests. A provider-backed read-only file workflow has been tested;
other workflows and event details remain under test. History and todo progress
are not implemented in that adapter.
Only one OpenCode 2 instance can own the shared state directory at a time. If
the plugin reloads while a request is pending, handle that request in OpenCode;
the adapter does not yet recover pending requests after a reload. The app does
not offer an Always approval because the saved scope may be broader than the
individual request. Ownership uses a local loopback port; if that port is in use,
the adapter leaves the shared state alone and reports the problem. A stale card
expires if its owning process stops updating it. If the event stream disconnects,
the adapter clears the card and stops; restart OpenCode to reconnect.

To remove the selected app, quit it and run `./scripts/uninstall.sh`. State and
the shared plugin are preserved by default. To remove the plugin as well, run
`OPENISLAND_REMOVE_PLUGIN=1 ./scripts/uninstall.sh`; `jq` is needed to remove
its entry from an existing OpenCode configuration.

## License

[MIT](LICENSE).
