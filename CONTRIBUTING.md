# Contributing

Issues and PRs are welcome. The codebase is intentionally tiny —
well under 2,000 lines of Swift + 250 lines of JS — so onboarding is fast.

## Workflow

1. **Open an issue first** for anything beyond a typo or trivial fix.
   We agree on direction, then land a PR.
2. Fork the repo.
3. Create a feature branch from `main`:
   ```bash
   git checkout -b feat/your-thing
   ```
4. Make your change.
5. Run the full test + build suite:
   ```bash
   swift build
   ./scripts/test.sh       # 36 Swift tests
   node Tests/plugin.test.js  # 35 plugin tests (Node 18+)
   ```
6. Open a PR. Reference the issue it closes. CI-friendly PRs with
   green tests merge first.

## Commit style

Use Conventional Commits:

```
feat: add hamburger menu to detail card
fix(plugin): dedupe session.idle on rapid status flips
docs: clarify ISLAND_STATE_DIR semantics
test: add coverage for unknown-event fallback
refactor: extract elapsed-time formatter
chore: bump version to 1.0.1
```

## Code style

- **Swift** — defaults are fine. 4-space indent. Match the surrounding
  style. Trim trailing whitespace.
- **JavaScript** — ESLint default + single quotes. The plugin is plain
  ES modules, no build step.
- **Shell** — `set -euo pipefail`. Quote everything. Test under macOS
  and BSD; Linux is best-effort.

## What we won't merge

- New required runtime dependencies (CocoaPods, Homebrew taps, npm
  packages the plugin can't avoid).
- Build configurations that need full Xcode (we keep the project
  Command-Line-Tools-only).
- Web technologies (no Electron, no Tauri). OpenIsland's promise is
  "tiny native binary".
- Hard-coded paths that break BSD / GNU portability in scripts.

## Architecture invariants

To keep the codebase small and sane:

- The plugin is the **only writer** of `state.json`. The app **never**
  writes it. (If you need server→app control, add a separate file.)
- The app **never** talks to opencode — it only reads the JSON. The
  plugin can be disabled; the app keeps working as a passive reader.
- `IslandState` raw values **must match** the strings the plugin
  writes. If you change one, change the other.
- All app code runs on `@MainActor`. No background threads in the app.

## Release process

Maintainer-only:

```bash
# Bump VERSION
git tag v1.x.y
./scripts/install.sh
git push --tags
```

Then attach the binary to the GitHub Release via the `gh` CLI:

```bash
gh release create v1.x.y dist/OpenIsland.app.tar.gz \
    --title "v1.x.y" --notes "…"
```

## License

By contributing you agree your work will be released under the
project's MIT license.
