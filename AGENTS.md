# AGENTS.md — OpenIsland

macOS menu-bar/notch indicator showing OpenCode activity. Swift app + OpenCode plugin exchanging state via ~/.config/openisland ($XDG_CONFIG_HOME when set).

## Run / test
Swift app: open the .xcodeproj/.xcworkspace in Xcode and build. Plugin lives in repo — follow its README for install/test.

## Rules for agents
- Read README.md first; it is authoritative over this file.
- Do not commit node_modules, build output, Logs/, or Temp/.
- Verify changes by running the repo's own tests/build before committing.
- One logical change per commit; push to main unless a branch workflow is documented.
