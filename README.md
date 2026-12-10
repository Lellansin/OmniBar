# OmniBar

All-in-one macOS productivity bar combining fast keyboard-driven app switching (Manico-style), menu bar item collapsing (Vanilla-style), and an extensible foundation for Spotlight, AI Agent session search, and Alfred-like workflows.

## Features

- **Global App Switcher**: Instant `⌥ + Key` (or custom modifier + key) global hotkeys via Carbon `RegisterEventHotKey` (no Accessibility permissions required).
- **Hold-Option HUD**: Hold `⌥` briefly to display a floating HUD of configured apps, their shortcut badges, and running indicators.
- **Menu Bar Manager**: Collapsible menu bar separator (`omnibar_toggle` + `omnibar_separator`) with optional auto-hide timer.
- **One-Click Migration**: Automatically imports existing configurations at runtime on your local machine from:
  - **Manico** (`~/Library/Preferences/im.manico.Manico.plist` + `~/Library/Application Support/im.manico.Manico/Manico.sqlite`)
  - **Vanilla** (`~/Library/Preferences/net.matthewpalmer.Vanilla.plist`)
- **Privacy First**: All configuration stays locally in `~/Library/Application Support/OmniBar/config.json`.

## Roadmap

- Spotlight-style instant file & app launcher
- AI Agent session search (Claude Code, Codex, Antigravity, etc.)
- Alfred-like scriptable workflows & command palette

## Build

```bash
swift test
./scripts/build-app.sh
```

The packaged `.app` bundle will be created at `dist/OmniBar.app`.

## License

MIT
