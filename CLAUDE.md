# CLAUDE.md

Project briefing for AI agents working in this repository. Read this first, keep it up to date.

## About the person you are working with

- Designer, **beginner in Swift/Xcode**, but has time and wants the best possible result.
- Explain *why* you change something, in plain language, in small steps. Prefer clarity over cleverness.
- Conversation may be in German or English. **Code, identifiers and comments are always English.**

## Product

A local-first, project-based **infinite-canvas board app for macOS** (think Miro/Milanote, but configured for one person and stored locally without limits).

- Boards for collecting, organizing, moving and linking ideas, inspiration and notes.
- Drag & drop and paste of project files (images first, later PDFs, video, fonts, colors, links).
- Items can be linked. Hovering a link to another board shows a **portal preview** of that board (first a cached snapshot, later a live mini canvas).
- Use cases: moodboards, testing colors/fonts/layouts, dumping information, comparing boards, **presenting without slides** (frames on the canvas), later collaboration.

## Tech stack

- Swift, **SwiftUI** UI, **AppKit** where SwiftUI falls short (event monitor, scroll view access, file panels, later NSTextView).
- Target: **macOS 14+** (uses `@Observable`). Mac only.
- No third-party packages without asking first.

## Current state (prototype v3)

Source files (all in `brett/`, a folder synced with Xcode, so new files there are built automatically):

| File | Contents |
|---|---|
| `MyApp.swift` | App entry `BrettApp`: creates the `CanvasModel`, window and menu commands |
| `CanvasTypes.swift` | Value types: `CanvasItem`, `ItemContent`, `Appearance`, `LineData`, `Tool`, `ShapeKind`, `ItemGroup`, `Guide`, layer types |
| `CanvasModel.swift` | `CanvasModel`: document + UI state and all editing logic |
| `CanvasCommands.swift` | Menu commands (arrange, group, align, view toggles) |
| `CanvasView.swift` | The canvas: world, marquee, tool gestures, drop/paste/file dialog, event monitor, HUD |
| `ItemView.swift` | One item: move gesture, resize handle, text editing, context menu |
| `ShapeViews.swift` | Shape, line and arrow drawing |
| `CanvasOverlays.swift` | Dot grid and snapping guides |
| `SelectionBars.swift` | Align bar and style bar |
| `ToolPalette.swift` | Tool palette on the left |
| `LayersPanel.swift` | Layers panel with drag-reorder, autoscroll, thumbnails |

Implemented: infinite canvas with pan/zoom (trackpad, pinch, ⌘+scroll), image drop/paste/file dialog, text items (TextEditor), shapes (rect, rounded rect, ellipse, triangle), lines and arrows, marquee selection, multi-move, resize handle, snapping to other items (guides) and optional snap-to-grid, align/distribute bar, z-order commands, groups (⌘G / ⇧⌘G), layers panel with drag-reorder and variable-speed autoscroll, dot grid, light background, tool palette (V select, H hand, T text, L line, A arrow, R rect, O ellipse, Space = temporary hand, Esc = select).

**Not implemented yet:** Undo/Redo, saving/loading, thumbnails/LOD, export, link/portal feature, typography, collaboration.

## Architecture rules

- `CanvasModel` (`@Observable`) is the single source of truth. Views only render it and call its methods. Keep logic out of views.
- Every object has a **UUID**. Never identify things by array index across calls.
- **Z-order = array order** of `CanvasModel.items` (last = front). Groups are `groupID` on items; members are kept contiguous via `displayTree()` / `rebuild(from:)`. Always change layer order through these helpers.
- **Camera:** `screen = canvas * zoom + offset`. Items store positions/sizes in canvas coordinates. Gestures use the named coordinate space `"viewport"` and divide by `zoom`.
- Separate **document state** (items, groups, boards) from **ephemeral UI state** (selection, camera, tool, hover). Only document state will be saved or synced.
- Make the canvas a **reusable component** (it will be embedded small for portals).
- Plan: every document change becomes an explicit **operation/command** (basis for Undo/Redo and later real-time collaboration). Prefer introducing this before adding many more features.

## Planned work (suggested order)

1. Undo/Redo via operations on the model.
   - Decided: a unit test target (Swift Testing) may be added for this.
   - Decided: several images dropped or pasted at once = one undo step.
2. Persistence: **vault** = normal folder (e.g. in Documents) with projects; each board is a readable **JSON** file (`*.board.json`, schema version field), assets in `assets/` named by content hash. Cross-board links by UUID. Use security-scoped bookmarks if sandboxed.
3. Performance: downsampled thumbnails (ImageIO), async loading off the main thread, disk cache, level of detail by zoom, draw only visible items. AppKit/Core Animation canvas only if still needed.
4. Links and portal preview, presentation frames.
5. Export: PDF per frame for clients; editable package (ZIP of JSON + referenced assets, like InDesign "Package"). Warn about missing fonts instead of bundling them.
6. Typography: replace `TextEditor` with an `NSTextView`-based editor storing attributed text (font, size, kerning, tracking, line height, paragraph indent, bullets, styles).
7. Collaboration (CRDT or CloudKit), presence, accounts. Keep EU data protection in mind.

## Conventions

- English identifiers and comments. UI strings: English base language with German translation via a **String Catalog** (`Localizable.xcstrings`). Do not hard-code new user-facing strings without localization.
- Prefer small, focused types and files. Propose splitting large files before adding big features.
- Avoid force unwraps. Handle failure cases (missing files, unreadable images).
- Keep SwiftUI views small; no heavy work in `body`.
- File dialogs: always `NSOpenPanel.begin { }`, never `runModal()`.

## Working agreement for agents

- One feature per task. After changes, **build the app** and fix errors before reporting.
- Do not delete, rename or move files, and do not change signing, entitlements or project settings, without asking.
- Make a short plan first for anything bigger than a small fix.
- Summarize what changed and what to test, in plain language.
- Remind the user to **commit to Git** before large changes.

## Known gotchas (learned the hard way)

- **Test with ⌘R in a real window.** Xcode Previews do not work reliably here (NSEvent monitors, file panels, focus).
- Project uses strict member imports: add `import Combine` where `Timer.publish`/`autoconnect()` is used, `import AppKit` where needed.
- In `ItemView`, `.position(...)` must come **after** the gestures, otherwise every item swallows all clicks.
- The canvas "world" is a large frame placed in an `.overlay` so it does not inflate the layout.
- App Sandbox needs *File Access → User Selected File: Read Only* to open dropped/selected files.
- The layers panel intentionally uses `VStack`, not `LazyVStack`: the row being dragged must stay alive while the list autoscrolls.
- SwiftUI's scroll-position preference can be stale on macOS; read the scroll position from the `NSScrollView` instead.
- `TextEditor` for text items so Enter inserts a line break (a plain `TextField` selects/commits).

## Definition of done

Builds without warnings that matter, works in a real run (⌘R), no regression in pan/zoom/drag smoothness with ~250 large images, README/CLAUDE.md updated if architecture changed.
