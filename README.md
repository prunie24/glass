# Glass

A calm, keyboard-first macOS scratchpad with a premium translucent aesthetic.
Plain-markdown storage at `~/glass/today.md`, daily auto-rollover, a hover
bar for quick formatting, and a sidebar of past notes. Local-only — no sync,
no account, no AI.

## Requirements

- macOS 14 (Sonoma) or newer
- Xcode Command Line Tools or Xcode (Swift 5.9+)

## Run

```bash
swift run -c release
```

Files live under `~/glass/`:

```
~/glass/
  today.md
  archive/YYYY-MM-DD.md
  images/img-<uuid>.png
  preferences.json
```

If you had an old `~/brain/` directory, Glass migrates it automatically on
first launch.

## Build a standalone `.app`

```bash
./scripts/bundle.sh   # creates Glass.app in ./build/
open ./build/Glass.app
```

## Keyboard shortcuts

| Shortcut         | Action                        |
| ---------------- | ----------------------------- |
| ⌘ ↩              | Insert task                   |
| ⌘ ⇧ U            | Insert bullet                 |
| ⌘ ⇧ P            | Insert project (#)            |
| ⇥ / ⇧ ⇥          | Indent / outdent              |
| ⌘ Y              | Toggle notes sidebar          |
| ⌘ F              | Find in document              |
| ⌘ ⇧ E            | Copy today to clipboard       |
| ⌘ ,              | Preferences                   |
| ⌘ /              | Shortcut cheatsheet           |
| ⌘-click checkbox | Toggle checked state          |

## Design principles

- Blank canvas first, chrome on demand
- Autosave is invisible (debounced, off the main thread)
- Every action has a keyboard shortcut
- Files are plain UTF-8 markdown — `grep -r ~/glass` works

## Not in scope

Sync, folders/tags, rich text, tables, drawings, AI features, plugins,
mobile app.
