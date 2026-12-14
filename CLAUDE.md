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
| `CanvasModel.swift` | `CanvasModel`: document + UI state, all editing logic, undo steps and undo/redo |
| `DocumentChange.swift` | `DocumentState` (snapshot), `DocumentChange` (one undo step as data), `apply(_:)` |
| `CanvasCommands.swift` | Menu commands (undo/redo, arrange, group, align, view toggles) |
| `CanvasView.swift` | The canvas: world, marquee, tool gestures, drop/paste/file dialog, event monitor, HUD |
| `ItemView.swift` | One item: move gesture, resize handle, text editing, context menu |
| `ShapeViews.swift` | Shape, line and arrow drawing |
| `CanvasOverlays.swift` | Dot grid and snapping guides |
| `SelectionBars.swift` | Align bar and style bar |
| `ToolPalette.swift` | Tool palette on the left |
| `LayersPanel.swift` | Layers panel with drag-reorder, autoscroll, thumbnails |

Tests: `brettTests/brettTests.swift` (target `brettTests`, Swift Testing), 42 tests.

Implemented: infinite canvas with pan/zoom (trackpad, pinch, ⌘+scroll), image drop/paste/file dialog, text items (TextEditor), shapes (rect, rounded rect, ellipse, triangle), lines and arrows, marquee selection, multi-move, resize handle, snapping to other items (guides) and optional snap-to-grid, align/distribute bar, z-order commands, groups (⌘G / ⇧⌘G), undo/redo (⌘Z / ⇧⌘Z), layers panel with drag-reorder and variable-speed autoscroll, dot grid, light background, tool palette (V select, H hand, T text, L line, A arrow, R rect, O ellipse, Space = temporary hand, Esc = select).

**Not implemented yet:** saving/loading, thumbnails/LOD, export, link/portal feature, typography, collaboration.

## Architecture rules

- `CanvasModel` (`@Observable`) is the single source of truth. Views only render it and call its methods. Keep logic out of views.
- Every object has a **UUID**. Never identify things by array index across calls.
- **Z-order = array order** of `CanvasModel.items` (last = front). Groups are `groupID` on items; members are kept contiguous via `displayTree()` / `rebuild(from:)`. Always change layer order through these helpers.
- **Camera:** `screen = canvas * zoom + offset`. Items store positions/sizes in canvas coordinates. Gestures use the named coordinate space `"viewport"` and divide by `zoom`.
- Separate **document state** (items, groups, boards) from **ephemeral UI state** (selection, camera, tool, hover). Only document state will be saved or synced.
- Make the canvas a **reusable component** (it will be embedded small for portals).
- Undo steps are done and are **before/after records** (`DocumentChange`). Real-time collaboration (planned work item 8) may need actual operations on top; we decide that when we get there.

## Undo/Redo

- **Rule:** every document change goes through a `CanvasModel` method and runs inside a step (`perform`, `beginStep`/`commitStep`, `performCoalesced`). Never mutate `model.items` / `model.groups` directly from a view. Every new action needs a unit test.
- The model keeps its **own undo history** (`CanvasModel.undoManager`, separate from the window's). Each user action is one named step (transaction); redo works because each undo registers its own reverse.
- A step is stored as a `DocumentChange`: before/after of only the touched items, layer order and groups only if they changed, plus selection before/after. A step that changes nothing in the document is not recorded (e.g. selecting, a click without drag).
- One drag (move, resize, draw) = one step. Several images dropped or pasted at once = one step.
- **Merge window 0.6 s:** repeated style changes of the same item (color picker or stepper drags) are one step until 0.6 s pass without a change. Typing is one step per editing session (until editing ends or another action runs), not time-based. ⌘Z first closes any open step (style change or typing), then undoes it, so nothing is lost or skipped.
- **No limit** on the number of undo steps (`levelsOfUndo` is not set). Steps keep deleted images in memory.
- Undo restores the selection from before the step.
- Edit menu shows the step's name ("Undo Move" etc., localized by the system) and is disabled when there is nothing to undo/redo. While a text item is being edited, ⌘Z / ⇧⌘Z go to the text field (menu items stay enabled); the text field's leftover history is cleared when editing starts or ends.
- **Not undoable on purpose:** zoom/pan, tool choice, selection clicks, expanding layers, showing/hiding panels, grid toggle.
- **Tests:** target `brettTests` (Swift Testing), 42 tests. To run them, select the brettTests scheme, then ⌘U.

## Planned work (suggested order)

1. **History panel:** a tab next to the layers panel showing a protocol of all steps, including undone (redo) steps, like Photoshop's History. Undone steps appear dimmed. Open question to decide when we plan it: read-only protocol or clickable to jump to a state.
2. **Properties panel:** a new tab for properties of the selection. The color picker (currently the `StyleBar` with fill, stroke, width, arrow tip) moves into it and gets simplified to match the rest of the board's design. Remove the floating bar once the panel replaces it, after asking.
   - Both tabs share one right-hand sidebar (Layers / Properties / History): plan the tab container once. Each of 1. and 2. is its own task with a short plan first.
3. Persistence: **vault** = normal folder (e.g. in Documents) with projects; each board is a readable **JSON** file (`*.board.json`, schema version field), assets in `assets/` named by content hash. Cross-board links by UUID. Use security-scoped bookmarks if sandboxed.
4. Performance: downsampled thumbnails (ImageIO), async loading off the main thread, disk cache, level of detail by zoom, draw only visible items. AppKit/Core Animation canvas only if still needed.
5. Links and portal preview, presentation frames.
6. Export: PDF per frame for clients; editable package (ZIP of JSON + referenced assets, like InDesign "Package"). Warn about missing fonts instead of bundling them.
7. Typography: replace `TextEditor` with an `NSTextView`-based editor storing attributed text (font, size, kerning, tracking, line height, paragraph indent, bullets, styles).
8. Collaboration (CRDT or CloudKit), presence, accounts. Keep EU data protection in mind.

## Conventions

- English identifiers and comments. UI strings: English base language with German translation via a **String Catalog** (`Localizable.xcstrings`). Do not hard-code new user-facing strings without localization.
  - Known exception (to-do): the undo step names ("Move", "Align", …) in `CanvasModel.swift` and `CanvasView.swift` are hard-coded English and appear in the Edit menu. Small job: wrap them so they show up in `Localizable.xcstrings` and add the German translations. (The String Catalog does not exist yet.)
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
