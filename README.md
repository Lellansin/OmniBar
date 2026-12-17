# OmniBar

All-in-one macOS productivity utility combining a Spotlight/Alfred-style command launcher, keyboard-driven app switcher, Spectacle-compatible window manager, and Vanilla-style menu bar manager.

## Features

- **Spotlight & Command Launcher** (`⌘ Space`):
  - Fuzzy application search across `/Applications`, `/System/Applications`, and `~/Applications`
  - Live math calculator (`2 + 3 * 4`, `= (10 + 5) / 2`) with instant clipboard copy
  - Custom commands: **Open URL** (`{query}` templates), **Shell Command** (`OMNIBAR_QUERY` + clipboard copy), **Open File / Folder**, and Alfred-style **Script Filter** (JSON array / `{"items": [...]}` / plain lines with exact-match ranking)
  - **Pluggable Workflows**: Drop `workflow.json` plugins into `~/Library/Application Support/OmniBar/workflows/<id>/` (e.g. [omnibar-feishu-docs](https://github.com/Lellansin/omnibar-feishu-docs), [omnibar-chrome](https://github.com/Lellansin/omnibar-chrome))
- **Clipboard History** (`⇧⌘C` or `cb` / `clip` in Launcher):
  - Alfred-style split view sharing the floating Launcher panel with live search, `All / Text / Images / Files` filters, and full preview pane
  - Supports text, PNG images, and file paths with SHA-256 deduplication, count or time-based retention (1/7/14/30 days), pinning (`⌘P`), deletion (`⌘⌫`), quick paste (`⌘1`–`⌘9`), and optional auto-paste (`↩`)
  - Ignores password managers & concealed pasteboard types (1Password, Bitwarden, Keychain Access)
- **Global App Switcher**:
  - Instant `⌥ + Key` (or custom shortcut) app switching & launching via Carbon `RegisterEventHotKey` (no Accessibility permission required)
  - Per-profile **Google Chrome** shortcuts (bind distinct hotkeys like `⌥Q` and `⌥R` to specific Chrome profiles)
  - Hold `⌥` briefly to display a floating app HUD with running indicators
- **Window Management**:
  - 18 Spectacle-compatible actions (halves with `1/2 → 2/3 → 1/3` cycling, fullscreen, center, quarters, thirds, multi-display proportional scaling, resize larger/smaller, per-app undo/redo)
  - Requires macOS Accessibility permission
- **URL Router** (Finicky-compatible):
  - Registers as a macOS default browser handler (`http` / `https`), rewrites matching URLs (scheme/host/path prefix), and dispatches links by regex, wildcard, or scheme to specific browsers or **Google Chrome** profiles
  - One-click import from local `~/.finicky.js` and built-in live URL tester
- **Menu Bar Manager**:
  - Collapsible menu bar separator (`omnibar_toggle` + `omnibar_separator`) with auto-hide timer
  - MacBook Notch optimization: 0pt expanded separator width (revealed on `⌘` hold for `⌘ + Drag`) and **Compact** / **Ultra Compact** menu bar spacing presets
- **Local Migration & Backup**:
  - Reads local preferences at runtime from **Manico**, **Vanilla**, and **Spectacle** without storing personal data in the repository
  - Unified local config at `~/Library/Application Support/OmniBar/config.json` with **Export / Import Config** and per-module toggles in **General** settings

## Build & Test

```bash
swift test
./scripts/build-app.sh
```

The packaged bundle is written to `dist/OmniBar.app`. Run `./scripts/setup-local-signing.sh` once to create a persistent self-signed local certificate (`~/.config/omnibar/signing.env`) so macOS Accessibility permissions survive rebuilds, or pass `SIGN_IDENTITY="Apple Development: ..."` to use a developer certificate.

## Roadmap

- AI Agent session search (Claude Code, Codex, Antigravity)
- Scriptable workflow chaining & multi-step actions

## License

MIT
